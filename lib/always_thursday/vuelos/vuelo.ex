defmodule AlwaysThursday.Vuelo do
  @moduledoc """
  Proceso de un vuelo. Hay uno solo por vuelo en todo el cluster: lo ubica Horde
  (`AlwaysThursday.HordeVueloSupervisor`) y se lo encuentra por `AlwaysThursday.HordeVueloRegistry`.

  Guarda los asientos disponibles (un contador por tipo) y las reservas. Todas las reservas y
  compras de un vuelo pasan por su mailbox de a una, así que dos compras nunca se pisan.

  ## Replicación (pasiva, con quórum propio)

  Cada nodo tiene una copia (`AlwaysThursday.VueloRespaldo`) del estado completo. Cada cambio se
  manda a todas las copias y se confirma solo si lo guardaron copias de **más de la mitad de los
  miembros** del cluster (la lista fija, contando los nodos caídos). Si no, se le contesta
  `{:error, :no_disponible}` al cliente y el cambio no se aplica.

  El estado del vuelo lleva una versión `{época, nodo, contador}`. El contador sube en cada
  escritura, aunque se rechace. Al relanzarse en otro nodo, el `Vuelo` usa la época más alta que
  encontró + 1: así sus escrituras siempre le ganan a las de un `Vuelo` viejo (fencing).

  ## Estado del proceso

  `%{restaurando: bool, vuelo_id: id, vuelo: mapa_del_vuelo_o_nil}`. Mientras restaura no tiene
  datos (`vuelo: nil`) y contesta `{:error, :no_disponible}` a todo.

  ## Cierre (lápida)

  Al vencer la oferta o agotarse los asientos, escribe con quórum el vuelo con `estado_vuelo:
  :cerrado` (cada copia que lo recibe termina sola), avisa a las reservas sin compra, detiene las
  copias que queden y termina con `:normal`. Si la lápida no junta mayoría, queda `:cerrando`:
  rechaza reservas y compras y reintenta cada 1 s.
  """

  # :transient: al cerrar termina con :normal y no se lo vuelve a levantar.
  use GenServer, restart: :transient

  alias AlwaysThursday.Usuario.Usuario
  alias AlwaysThursday.VueloRespaldo

  @tipos_de_asiento [:ventana, :pasillo, :centro]

  @tiempo_maximo_escritura_ms 1_000
  @tiempo_maximo_restauracion_ms 5_000
  @tiempo_maximo_cliente_ms 6_000
  @espera_entre_reintentos_ms 1_000

  # Antes de decidir que es nuevo, se vuelve a mirar :pg cada 50 ms hasta 300 ms (ver
  # tiene_copias_esperando?/2).
  @espera_maxima_copias_ms 300
  @espera_entre_busquedas_copias_ms 50

  # El valor {origen, destino} en el registry permite que un interés encuentre los vuelos de su
  # ruta sin consultar a cada proceso.
  def start_link(
        %{vuelo_id: vuelo_id, vuelo_origen: vuelo_origen, vuelo_destino: vuelo_destino} = args
      ) do
    GenServer.start_link(__MODULE__, args,
      name:
        {:via, Horde.Registry,
         {AlwaysThursday.HordeVueloRegistry, vuelo_id, {vuelo_origen, vuelo_destino}}}
    )
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # Devuelve {:ok, datos_del_vuelo} (sin las reservas; los vuelo_asiento_* son los disponibles) o
  # {:error, :no_disponible} si el vuelo se está restaurando.
  def obtener_datos(vuelo_id) do
    GenServer.call(nombre_del_proceso(vuelo_id), :get_status, @tiempo_maximo_cliente_ms)
  end

  # Anota la reserva. No ocupa asiento: se puede reservar aunque haya más reservas que asientos.
  # Devuelve :ok o {:error, motivo}, con motivo :reserva_existente o :no_disponible.
  def reservar(vuelo_id, usuario_id) do
    GenServer.call(
      nombre_del_proceso(vuelo_id),
      {:reservar, usuario_id},
      @tiempo_maximo_cliente_ms
    )
  end

  # pedido_asientos: %{ventana: n, pasillo: n, centro: n, cualquiera: n}.
  # Devuelve {:ok, asientos_asignados} (%{ventana: n, pasillo: n, centro: n}, con "cualquiera" ya
  # resuelto) o {:error, motivo}, con motivo :sin_reserva, :compra_existente,
  # {:sin_lugar, tipos_faltantes} o :no_disponible.
  def comprar(vuelo_id, usuario_id, pedido_asientos) do
    GenServer.call(
      nombre_del_proceso(vuelo_id),
      {:comprar, usuario_id, pedido_asientos},
      @tiempo_maximo_cliente_ms
    )
  end

  defp nombre_del_proceso(vuelo_id) do
    {:via, Horde.Registry, {AlwaysThursday.HordeVueloRegistry, vuelo_id}}
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks: creación y restauración
  # ---------------------------------------------------------------------------------------------

  # Si el vuelo ya tiene copias, Horde lo está relanzando: arranca "restaurando" y restaura en
  # handle_continue (el init no puede fallar, porque Horde no reintenta un init que falla).
  # Si no ve copias (después de esperar hasta 300 ms a que :pg se ponga al día), es nuevo: crea una
  # copia en cada nodo conectado y esa es su primera escritura con quórum. Sin mayoría, no se crea.
  def init(%{vuelo_id: vuelo_id} = args) do
    if tiene_copias_esperando?(vuelo_id, @espera_maxima_copias_ms) do
      estado_proceso = %{restaurando: true, vuelo_id: vuelo_id, vuelo: nil}
      {:ok, estado_proceso, {:continue, :restaurar}}
    else
      crear_vuelo_nuevo(args)
    end
  end

  def handle_continue(:restaurar, estado_proceso) do
    restaurar(estado_proceso)
  end

  # Se publica en handle_continue para no bloquear a quien crea el vuelo.
  # Si el vuelo se restaura vuelve a publicar; los intereses deduplican por vuelo_id.
  def handle_continue(:publicar, estado_proceso) do
    vuelo = estado_proceso.vuelo

    Phoenix.PubSub.broadcast(
      AlwaysThursday.PubSub,
      topico(vuelo.vuelo_origen, vuelo.vuelo_destino, vuelo.vuelo_fecha_salida),
      {:vuelo_creado, datos_publicos(vuelo)}
    )

    {:noreply, estado_proceso}
  end

  # Cierre por completitud: ya se le contestó al comprador; ahora se escribe la lápida.
  def handle_continue({:cerrar, motivo_cierre}, estado_proceso) do
    cerrar(estado_proceso, motivo_cierre)
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks: pedidos
  # ---------------------------------------------------------------------------------------------

  # Mientras restaura, contesta a todo el mismo error que una escritura sin mayoría.
  def handle_call(_pedido, _from, %{restaurando: true} = estado_proceso) do
    {:reply, {:error, :no_disponible}, estado_proceso}
  end

  def handle_call(:get_status, _from, estado_proceso) do
    {:reply, {:ok, datos_publicos(estado_proceso.vuelo)}, estado_proceso}
  end

  # Mientras cierra (la lápida no juntó mayoría), rechaza reservas y compras.
  def handle_call(_pedido, _from, %{vuelo: %{estado_vuelo: :cerrando}} = estado_proceso) do
    {:reply, {:error, :no_disponible}, estado_proceso}
  end

  def handle_call({:reservar, usuario_id}, _from, estado_proceso) do
    vuelo = estado_proceso.vuelo

    if Map.has_key?(vuelo.reservas, usuario_id) do
      {:reply, {:error, :reserva_existente}, estado_proceso}
    else
      reservas_actualizadas = Map.put(vuelo.reservas, usuario_id, nil)
      vuelo_con_reserva = %{vuelo | reservas: reservas_actualizadas}

      case escribir_con_quorum(estado_proceso, vuelo_con_reserva) do
        {:confirmado, estado_confirmado} ->
          {:reply, :ok, estado_confirmado}

        {:rechazado, estado_sin_cambios} ->
          {:reply, {:error, :no_disponible}, estado_sin_cambios}
      end
    end
  end

  def handle_call({:comprar, usuario_id, pedido_asientos}, _from, estado_proceso) do
    vuelo = estado_proceso.vuelo

    case Map.fetch(vuelo.reservas, usuario_id) do
      :error ->
        {:reply, {:error, :sin_reserva}, estado_proceso}

      {:ok, nil} ->
        case asignar_asientos(vuelo, pedido_asientos) do
          {:ok, asientos_asignados} ->
            confirmar_compra(estado_proceso, usuario_id, asientos_asignados)

          {:error, tipos_faltantes} ->
            # Todo o nada: no se toca nada y la reserva sigue activa para volver a elegir.
            {:reply, {:error, {:sin_lugar, tipos_faltantes}}, estado_proceso}
        end

      {:ok, _asientos_ya_comprados} ->
        {:reply, {:error, :compra_existente}, estado_proceso}
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks: mensajes propios
  # ---------------------------------------------------------------------------------------------

  def handle_info(:reintentar_restauracion, estado_proceso) do
    restaurar(estado_proceso)
  end

  # Lo programa programar_fin_oferta/1. Entra por el mailbox como cualquier mensaje, así que
  # nunca corta una compra por la mitad. Si el vuelo ya está cerrando, el reintento de la lápida
  # se encarga.
  def handle_info(:fin_oferta, estado_proceso) do
    if estado_proceso.vuelo.estado_vuelo == :cerrando do
      {:noreply, estado_proceso}
    else
      cerrar(estado_proceso, :vencio_oferta)
    end
  end

  def handle_info(:reintentar_lapida, estado_proceso) do
    cerrar(estado_proceso, estado_proceso.vuelo.motivo_cierre)
  end

  # ---------------------------------------------------------------------------------------------
  # Creación
  # ---------------------------------------------------------------------------------------------

  # La vista local de :pg puede estar atrasada (por ejemplo, si Horde relanza el vuelo en un nodo
  # recién conectado): si no ve copias, vuelve a mirar cada 50 ms hasta 300 ms antes de concluir que
  # no hay. Si sigue sin verlas, el vuelo se trata como nuevo (la ventana se achica, no desaparece).
  # Corre en el init, o sea dentro del supervisor de Horde del nodo: mientras espera, ese
  # supervisor no atiende a nadie más. Un vuelo realmente nuevo siempre espera los 300 ms.
  defp tiene_copias_esperando?(vuelo_id, tiempo_restante_ms) do
    cond do
      VueloRespaldo.tiene_copias?(vuelo_id) ->
        true

      tiempo_restante_ms <= 0 ->
        false

      true ->
        Process.sleep(@espera_entre_busquedas_copias_ms)
        tiene_copias_esperando?(vuelo_id, tiempo_restante_ms - @espera_entre_busquedas_copias_ms)
    end
  end

  defp crear_vuelo_nuevo(%{
         vuelo_id: vuelo_id,
         vuelo_nombre: vuelo_nombre,
         vuelo_avion: vuelo_avion,
         vuelo_origen: vuelo_origen,
         vuelo_destino: vuelo_destino,
         vuelo_fecha_salida: vuelo_fecha_salida,
         vuelo_fecha_llegada: vuelo_fecha_llegada,
         vuelo_hora_salida: vuelo_hora_salida,
         vuelo_hora_llegada: vuelo_hora_llegada,
         vuelo_asiento_ventana: vuelo_asiento_ventana,
         vuelo_asiento_pasillo: vuelo_asiento_pasillo,
         vuelo_asiento_centro: vuelo_asiento_centro,
         vuelo_tiempo_oferta_minutos: vuelo_tiempo_oferta_minutos
       }) do
    # Se guarda el momento de fin (UTC), no solo la duración: así un Vuelo restaurado programa el
    # timer con lo que falta hasta ese momento.
    duracion_oferta_segundos = vuelo_tiempo_oferta_minutos * 60
    vuelo_fin_oferta = DateTime.add(DateTime.utc_now(), duracion_oferta_segundos, :second)

    vuelo_inicial = %{
      vuelo_id: vuelo_id,
      vuelo_nombre: vuelo_nombre,
      vuelo_avion: vuelo_avion,
      vuelo_origen: vuelo_origen,
      vuelo_destino: vuelo_destino,
      vuelo_fecha_salida: vuelo_fecha_salida,
      vuelo_fecha_llegada: vuelo_fecha_llegada,
      vuelo_hora_salida: vuelo_hora_salida,
      vuelo_hora_llegada: vuelo_hora_llegada,
      vuelo_asiento_ventana: vuelo_asiento_ventana,
      vuelo_asiento_pasillo: vuelo_asiento_pasillo,
      vuelo_asiento_centro: vuelo_asiento_centro,
      vuelo_tiempo_oferta_minutos: vuelo_tiempo_oferta_minutos,
      vuelo_fin_oferta: vuelo_fin_oferta,
      # usuario_id => nil (reservó y todavía no compró) o %{ventana: n, pasillo: n, centro: n}
      reservas: %{},
      # {época, nodo, contador}: la creación es la primera escritura de la época 1.
      version: {1, node(), 1},
      # :abierto, :cerrando (la lápida no juntó mayoría) o :cerrado (lápida escrita).
      estado_vuelo: :abierto,
      # :vencio_oferta o :asientos_agotados cuando empieza a cerrar.
      motivo_cierre: nil
    }

    nodos_conectados = [node() | Node.list()]

    nodos_con_copia =
      VueloRespaldo.crear_copias_en_nodos(
        vuelo_id,
        vuelo_inicial,
        nodos_conectados,
        @tiempo_maximo_escritura_ms
      )

    if hay_mayoria?(nodos_con_copia) do
      IO.puts("Vuelo #{vuelo_nombre} iniciado en #{node()}")
      programar_fin_oferta(vuelo_fin_oferta)
      estado_proceso = %{restaurando: false, vuelo_id: vuelo_id, vuelo: vuelo_inicial}
      {:ok, estado_proceso, {:continue, :publicar}}
    else
      # Las copias que sí se crearon quedan huérfanas (decidido: no molestan).
      {:stop, :no_disponible}
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Restauración
  # ---------------------------------------------------------------------------------------------

  # Pide el estado a todas las copias y, si contestaron copias de más de la mitad de los miembros,
  # se queda con la versión más alta. Si no, sigue "restaurando" y reintenta en 1 s.
  defp restaurar(estado_proceso) do
    vuelo_id = estado_proceso.vuelo_id
    estados_leidos = VueloRespaldo.leer_copias(vuelo_id, @tiempo_maximo_restauracion_ms)

    nodos_que_contestaron =
      Enum.uniq(Enum.map(estados_leidos, fn {nodo, _estado_vuelo} -> nodo end))

    if hay_mayoria?(length(nodos_que_contestaron)) do
      vuelo_mas_reciente = VueloRespaldo.estado_mas_reciente(estados_leidos)

      if vuelo_mas_reciente.estado_vuelo == :cerrado do
        # La lápida ya se escribió: el vuelo terminó.
        {:stop, :normal, estado_proceso}
      else
        {epoca_mas_alta, _nodo, _contador} = vuelo_mas_reciente.version
        version_restaurada = {epoca_mas_alta + 1, node(), 0}
        vuelo_restaurado = %{vuelo_mas_reciente | version: version_restaurada}

        IO.puts("Vuelo #{vuelo_restaurado.vuelo_nombre} restaurado en #{node()}")
        programar_fin_oferta(vuelo_restaurado.vuelo_fin_oferta)
        estado_restaurado = %{estado_proceso | restaurando: false, vuelo: vuelo_restaurado}
        {:noreply, estado_restaurado, {:continue, :publicar}}
      end
    else
      Process.send_after(self(), :reintentar_restauracion, @espera_entre_reintentos_ms)
      {:noreply, estado_proceso}
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Escritura con quórum
  # ---------------------------------------------------------------------------------------------

  # Manda vuelo_cambiado (con la versión siguiente) a todas las copias. Devuelve
  # {:confirmado, estado_proceso_con_el_cambio} o {:rechazado, estado_proceso_sin_el_cambio}; en
  # los dos casos la versión queda consumida, así no se reutiliza.
  defp escribir_con_quorum(estado_proceso, vuelo_cambiado) do
    {epoca, nodo, contador} = estado_proceso.vuelo.version
    version_nueva = {epoca, nodo, contador + 1}
    vuelo_con_version = %{vuelo_cambiado | version: version_nueva}

    nodos_que_guardaron =
      VueloRespaldo.guardar_en_copias(
        estado_proceso.vuelo_id,
        vuelo_con_version,
        @tiempo_maximo_escritura_ms
      )

    if hay_mayoria?(nodos_que_guardaron) do
      {:confirmado, %{estado_proceso | vuelo: vuelo_con_version}}
    else
      vuelo_sin_cambios = %{estado_proceso.vuelo | version: version_nueva}
      {:rechazado, %{estado_proceso | vuelo: vuelo_sin_cambios}}
    end
  end

  # Mayoría = más de la mitad de los miembros de la lista fija (incluidos los caídos). Se le pide
  # la lista al HordeVueloRegistry y no al HordeVueloSupervisor: el supervisor ejecuta el init de
  # sus hijos dentro de su propio proceso, y pedírsela desde el init de un Vuelo lo bloquearía.
  # Los dos tienen la misma lista (dar_de_baja_nodo actualiza los seis módulos Horde).
  defp hay_mayoria?(cantidad_de_nodos) do
    miembros = Horde.Cluster.members(AlwaysThursday.HordeVueloRegistry)
    cantidad_de_nodos > div(length(miembros), 2)
  end

  # ---------------------------------------------------------------------------------------------
  # Compra
  # ---------------------------------------------------------------------------------------------

  # Devuelve {:ok, asientos_asignados} o {:error, tipos_faltantes}. No cambia el estado.
  defp asignar_asientos(vuelo, pedido_asientos) do
    asientos_disponibles = asientos_disponibles(vuelo)

    # Primero los tipos pedidos explícitamente.
    tipos_faltantes =
      Enum.filter(@tipos_de_asiento, fn tipo ->
        Map.fetch!(pedido_asientos, tipo) > Map.fetch!(asientos_disponibles, tipo)
      end)

    if tipos_faltantes != [] do
      {:error, tipos_faltantes}
    else
      disponibles_despues_de_lo_pedido =
        Map.new(@tipos_de_asiento, fn tipo ->
          {tipo, Map.fetch!(asientos_disponibles, tipo) - Map.fetch!(pedido_asientos, tipo)}
        end)

      asientos_pedidos_por_tipo = Map.take(pedido_asientos, @tipos_de_asiento)

      # Después "cualquiera", con lo que sobró.
      resultado_cualquiera =
        asignar_cualquiera(
          pedido_asientos.cualquiera,
          disponibles_despues_de_lo_pedido,
          asientos_pedidos_por_tipo
        )

      case resultado_cualquiera do
        {:ok, asientos_asignados} -> {:ok, asientos_asignados}
        :sin_lugar -> {:error, [:cualquiera]}
      end
    end
  end

  # "Cualquiera" se resuelve de a un asiento, al azar entre los tipos que todavía tienen lugar.
  defp asignar_cualquiera(0, _asientos_disponibles, asientos_asignados) do
    {:ok, asientos_asignados}
  end

  defp asignar_cualquiera(cantidad_restante, asientos_disponibles, asientos_asignados) do
    tipos_con_lugar =
      Enum.filter(@tipos_de_asiento, fn tipo ->
        Map.fetch!(asientos_disponibles, tipo) > 0
      end)

    case tipos_con_lugar do
      [] ->
        :sin_lugar

      _hay_lugar ->
        tipo_elegido = Enum.random(tipos_con_lugar)

        disponibles_actualizados =
          Map.update!(asientos_disponibles, tipo_elegido, fn cantidad -> cantidad - 1 end)

        asignados_actualizados =
          Map.update!(asientos_asignados, tipo_elegido, fn cantidad -> cantidad + 1 end)

        asignar_cualquiera(
          cantidad_restante - 1,
          disponibles_actualizados,
          asignados_actualizados
        )
    end
  end

  # Primero se replica; recién con la compra confirmada en la mayoría se avisa al Usuario (y sale
  # el mail). Si era el último asiento, se le contesta al comprador y después se cierra.
  defp confirmar_compra(estado_proceso, usuario_id, asientos_asignados) do
    vuelo = estado_proceso.vuelo

    vuelo_con_compra = %{
      vuelo
      | vuelo_asiento_ventana: vuelo.vuelo_asiento_ventana - asientos_asignados.ventana,
        vuelo_asiento_pasillo: vuelo.vuelo_asiento_pasillo - asientos_asignados.pasillo,
        vuelo_asiento_centro: vuelo.vuelo_asiento_centro - asientos_asignados.centro,
        reservas: Map.put(vuelo.reservas, usuario_id, asientos_asignados)
    }

    case escribir_con_quorum(estado_proceso, vuelo_con_compra) do
      {:rechazado, estado_sin_cambios} ->
        {:reply, {:error, :no_disponible}, estado_sin_cambios}

      {:confirmado, estado_confirmado} ->
        datos_compra = Map.put(datos_para_aviso(vuelo), :asientos_asignados, asientos_asignados)
        Usuario.notificar_compra_confirmada(usuario_id, datos_compra)

        if quedan_asientos?(estado_confirmado.vuelo) do
          {:reply, {:ok, asientos_asignados}, estado_confirmado}
        else
          {:reply, {:ok, asientos_asignados}, estado_confirmado,
           {:continue, {:cerrar, :asientos_agotados}}}
        end
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Cierre
  # ---------------------------------------------------------------------------------------------

  # Calcula cuánto falta hasta vuelo_fin_oferta (no usa la duración), para que sirva igual cuando
  # el estado viene de una restauración. Si ya venció, el mensaje llega enseguida.
  defp programar_fin_oferta(vuelo_fin_oferta) do
    milisegundos_restantes = DateTime.diff(vuelo_fin_oferta, DateTime.utc_now(), :millisecond)
    milisegundos_a_esperar = max(milisegundos_restantes, 0)
    Process.send_after(self(), :fin_oferta, milisegundos_a_esperar)
  end

  # Escribe la lápida con quórum. Si la mayoría la guardó: avisa a las reservas sin compra,
  # detiene las copias que queden y termina. Si no: queda :cerrando y reintenta en 1 s.
  defp cerrar(estado_proceso, motivo_cierre) do
    vuelo_cerrado = %{
      estado_proceso.vuelo
      | estado_vuelo: :cerrado,
        motivo_cierre: motivo_cierre
    }

    case escribir_con_quorum(estado_proceso, vuelo_cerrado) do
      {:confirmado, estado_confirmado} ->
        cancelar_reservas_pendientes(estado_confirmado.vuelo, motivo_cierre)
        VueloRespaldo.detener_copias(estado_confirmado.vuelo_id, @tiempo_maximo_escritura_ms)
        {:stop, :normal, estado_confirmado}

      {:rechazado, estado_sin_cambios} ->
        vuelo_cerrando = %{
          estado_sin_cambios.vuelo
          | estado_vuelo: :cerrando,
            motivo_cierre: motivo_cierre
        }

        Process.send_after(self(), :reintentar_lapida, @espera_entre_reintentos_ms)
        {:noreply, %{estado_sin_cambios | vuelo: vuelo_cerrando}}
    end
  end

  # Se avisa solo a las reservas sin compra. Es un cast a cada Usuario: el Vuelo no espera.
  defp cancelar_reservas_pendientes(vuelo, motivo_cancelacion) do
    datos_cancelacion =
      Map.put(datos_para_aviso(vuelo), :motivo_cancelacion, motivo_cancelacion)

    Enum.each(vuelo.reservas, fn {usuario_id, asientos_comprados} ->
      if asientos_comprados == nil do
        Usuario.notificar_reserva_cancelada(usuario_id, datos_cancelacion)
      end
    end)
  end

  # ---------------------------------------------------------------------------------------------
  # Auxiliares
  # ---------------------------------------------------------------------------------------------

  defp asientos_disponibles(vuelo) do
    %{
      ventana: vuelo.vuelo_asiento_ventana,
      pasillo: vuelo.vuelo_asiento_pasillo,
      centro: vuelo.vuelo_asiento_centro
    }
  end

  defp quedan_asientos?(vuelo) do
    vuelo.vuelo_asiento_ventana + vuelo.vuelo_asiento_pasillo + vuelo.vuelo_asiento_centro > 0
  end

  # Lo que ve el resto del sistema: sin las reservas ni los datos internos de la replicación.
  defp datos_publicos(vuelo) do
    Map.drop(vuelo, [:reservas, :version, :estado_vuelo, :motivo_cierre])
  end

  # Lo que necesita el Usuario para armar el mail de compra o de cancelación.
  defp datos_para_aviso(vuelo) do
    Map.take(vuelo, [
      :vuelo_id,
      :vuelo_nombre,
      :vuelo_origen,
      :vuelo_destino,
      :vuelo_fecha_salida,
      :vuelo_hora_salida
    ])
  end

  # Mismo formato que InteresVuelo: "ORIGEN:DESTINO:AAAA-MM".
  defp topico(origen, destino, %Date{year: anio, month: mes}) do
    "#{origen}:#{destino}:#{anio}-#{String.pad_leading(Integer.to_string(mes), 2, "0")}"
  end
end
