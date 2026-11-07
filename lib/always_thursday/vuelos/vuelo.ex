defmodule AlwaysThursday.Vuelo do
  @moduledoc """
  Proceso de un vuelo. Se crea a demanda.

  Guarda los asientos disponibles (un contador por tipo) y las reservas. Todas las reservas y
  compras de un vuelo pasan por su mailbox de a una, así que dos compras nunca se pisan.

  Se cierra cuando vence la oferta o cuando se venden todos los asientos: avisa a cada reserva
  sin compra que se canceló y termina con `:normal`, con lo que sale del Registry.
  """

  # :transient: al cerrar termina con :normal y el supervisor no lo vuelve a levantar.
  # Si crashea, sí se levanta con los argumentos originales: oferta desde cero y sin reservas.
  use GenServer, restart: :transient

  alias AlwaysThursday.Usuario.Usuario

  @tipos_de_asiento [:ventana, :pasillo, :centro]

  # El valor {origen, destino} en el Registry permite que un interés encuentre los vuelos
  # de su ruta sin consultar a cada proceso.
  def start_link(
        %{vuelo_id: vuelo_id, vuelo_origen: vuelo_origen, vuelo_destino: vuelo_destino} = args
      ) do
    GenServer.start_link(__MODULE__, args,
      name:
        {:via, Registry, {AlwaysThursday.VueloRegistry, vuelo_id, {vuelo_origen, vuelo_destino}}}
    )
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # Devuelve los datos del vuelo sin las reservas. Los vuelo_asiento_* son los disponibles.
  def obtener_datos(vuelo_id) do
    GenServer.call({:via, Registry, {AlwaysThursday.VueloRegistry, vuelo_id}}, :get_status)
  end

  # Anota la reserva. No ocupa asiento: se puede reservar aunque haya más reservas que asientos.
  # Devuelve :ok o {:error, :reserva_existente}.
  def reservar(vuelo_id, usuario_id) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.VueloRegistry, vuelo_id}},
      {:reservar, usuario_id}
    )
  end

  # pedido_asientos: %{ventana: n, pasillo: n, centro: n, cualquiera: n}.
  # Devuelve {:ok, asientos_asignados} (%{ventana: n, pasillo: n, centro: n}, con "cualquiera" ya
  # resuelto) o {:error, motivo}, con motivo :sin_reserva, :compra_existente o
  # {:sin_lugar, tipos_faltantes}.
  def comprar(vuelo_id, usuario_id, pedido_asientos) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.VueloRegistry, vuelo_id}},
      {:comprar, usuario_id, pedido_asientos}
    )
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------------------------------------

  def init(%{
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
    IO.puts("Vuelo #{vuelo_nombre} iniciado")

    # Se guarda el momento de fin (UTC), no solo la duración: el timer se programa con lo que
    # falta hasta ese momento.
    duracion_oferta_segundos = vuelo_tiempo_oferta_minutos * 60
    vuelo_fin_oferta = DateTime.add(DateTime.utc_now(), duracion_oferta_segundos, :second)
    programar_fin_oferta(vuelo_fin_oferta)

    {:ok,
     %{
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
       reservas: %{}
     }, {:continue, :publicar}}
  end

  # Se publica en handle_continue para no bloquear a quien crea el vuelo.
  # Si el vuelo se reinicia vuelve a publicar; los intereses deduplican por vuelo_id.
  def handle_continue(:publicar, estado) do
    Phoenix.PubSub.broadcast(
      AlwaysThursday.PubSub,
      topico(estado.vuelo_origen, estado.vuelo_destino, estado.vuelo_fecha_salida),
      {:vuelo_creado, datos_publicos(estado)}
    )

    {:noreply, estado}
  end

  def handle_call(:get_status, _from, estado) do
    {:reply, datos_publicos(estado), estado}
  end

  def handle_call({:reservar, usuario_id}, _from, estado) do
    if Map.has_key?(estado.reservas, usuario_id) do
      {:reply, {:error, :reserva_existente}, estado}
    else
      reservas_actualizadas = Map.put(estado.reservas, usuario_id, nil)
      {:reply, :ok, %{estado | reservas: reservas_actualizadas}}
    end
  end

  def handle_call({:comprar, usuario_id, pedido_asientos}, _from, estado) do
    case Map.fetch(estado.reservas, usuario_id) do
      :error ->
        {:reply, {:error, :sin_reserva}, estado}

      {:ok, nil} ->
        case asignar_asientos(estado, pedido_asientos) do
          {:ok, asientos_asignados} ->
            confirmar_compra(estado, usuario_id, asientos_asignados)

          {:error, tipos_faltantes} ->
            # Todo o nada: no se toca nada y la reserva sigue activa para volver a elegir.
            {:reply, {:error, {:sin_lugar, tipos_faltantes}}, estado}
        end

      {:ok, _asientos_ya_comprados} ->
        {:reply, {:error, :compra_existente}, estado}
    end
  end

  # Lo programa programar_fin_oferta/1. Entra por el mailbox como cualquier mensaje, así que
  # nunca corta una compra por la mitad.
  def handle_info(:fin_oferta, estado) do
    cancelar_reservas_pendientes(estado, :vencio_oferta)
    {:stop, :normal, estado}
  end

  # ---------------------------------------------------------------------------------------------
  # Compra
  # ---------------------------------------------------------------------------------------------

  # Devuelve {:ok, asientos_asignados} o {:error, tipos_faltantes}. No cambia el estado.
  defp asignar_asientos(estado, pedido_asientos) do
    asientos_disponibles = asientos_disponibles(estado)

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

  defp confirmar_compra(estado, usuario_id, asientos_asignados) do
    estado_con_compra = %{
      estado
      | vuelo_asiento_ventana: estado.vuelo_asiento_ventana - asientos_asignados.ventana,
        vuelo_asiento_pasillo: estado.vuelo_asiento_pasillo - asientos_asignados.pasillo,
        vuelo_asiento_centro: estado.vuelo_asiento_centro - asientos_asignados.centro,
        reservas: Map.put(estado.reservas, usuario_id, asientos_asignados)
    }

    datos_compra = Map.put(datos_para_aviso(estado), :asientos_asignados, asientos_asignados)
    Usuario.notificar_compra_confirmada(usuario_id, datos_compra)

    if quedan_asientos?(estado_con_compra) do
      {:reply, {:ok, asientos_asignados}, estado_con_compra}
    else
      # Cierre por completitud: se le responde al comprador y después el proceso termina.
      cancelar_reservas_pendientes(estado_con_compra, :asientos_agotados)
      {:stop, :normal, {:ok, asientos_asignados}, estado_con_compra}
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Cierre
  # ---------------------------------------------------------------------------------------------

  # Calcula cuánto falta hasta vuelo_fin_oferta (no usa la duración), para que sirva igual el día
  # que el estado se restaure desde un respaldo. Si ya venció, el mensaje llega enseguida.
  defp programar_fin_oferta(vuelo_fin_oferta) do
    milisegundos_restantes = DateTime.diff(vuelo_fin_oferta, DateTime.utc_now(), :millisecond)
    milisegundos_a_esperar = max(milisegundos_restantes, 0)
    Process.send_after(self(), :fin_oferta, milisegundos_a_esperar)
  end

  # Se avisa solo a las reservas sin compra. Es un cast a cada Usuario: el Vuelo no espera.
  defp cancelar_reservas_pendientes(estado, motivo_cancelacion) do
    datos_cancelacion =
      Map.put(datos_para_aviso(estado), :motivo_cancelacion, motivo_cancelacion)

    Enum.each(estado.reservas, fn {usuario_id, asientos_comprados} ->
      if asientos_comprados == nil do
        Usuario.notificar_reserva_cancelada(usuario_id, datos_cancelacion)
      end
    end)
  end

  # ---------------------------------------------------------------------------------------------
  # Auxiliares
  # ---------------------------------------------------------------------------------------------

  defp asientos_disponibles(estado) do
    %{
      ventana: estado.vuelo_asiento_ventana,
      pasillo: estado.vuelo_asiento_pasillo,
      centro: estado.vuelo_asiento_centro
    }
  end

  defp quedan_asientos?(estado) do
    estado.vuelo_asiento_ventana + estado.vuelo_asiento_pasillo + estado.vuelo_asiento_centro > 0
  end

  # Lo que ve el resto del sistema: todo menos las reservas de los usuarios.
  defp datos_publicos(estado) do
    Map.delete(estado, :reservas)
  end

  # Lo que necesita el Usuario para armar el mail de compra o de cancelación.
  defp datos_para_aviso(estado) do
    Map.take(estado, [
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
