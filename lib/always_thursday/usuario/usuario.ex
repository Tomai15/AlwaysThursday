defmodule AlwaysThursday.Usuario.Usuario do
  @moduledoc """
  Proceso de un usuario. Hay uno solo por usuario en todo el cluster: lo ubica Horde
  (`AlwaysThursday.HordeUsuarioSupervisor`) y se lo encuentra por
  `AlwaysThursday.HordeUsuarioRegistry`.

  Crea, lista y elimina sus intereses de vuelo, y es quien se comunica con la persona: arma los
  mails (vuelo coincidente, compra confirmada, reserva cancelada), los encarga a
  `EnvioMailSupervisor` y guarda un registro de cada aviso en su estado.

  ## Replicación

  Igual que `AlwaysThursday.Vuelo` (la lógica está duplicada a propósito): copias
  `AlwaysThursday.Usuario.UsuarioRespaldo` en cada nodo, escritura con quórum, versión
  `{época, nodo, contador}`, restauración al relanzarse y `{:error, :no_disponible}` mientras
  restaura o si una escritura no junta mayoría.

  Cada aviso se **escribe primero** con quórum y el mail sale solo si la escritura se confirmó.
  Los avisos que llegan por `cast` (compra confirmada, reserva cancelada) no tienen a quién
  contestarle un error: si no se pueden guardar, quedan en `avisos_por_guardar` y se reintentan
  cada 1 s. Esa lista vive solo en este proceso (se pierde si se reinicia).

  ## Estado del proceso

  `%{restaurando: bool, usuario_id: id, usuario: mapa_del_usuario_o_nil, avisos_por_guardar: [...]}`.
  """
  use GenServer

  alias AlwaysThursday.EnvioMail.EnvioMailSupervisor
  alias AlwaysThursday.HordeInteresVueloSupervisor
  alias AlwaysThursday.Usuario.UsuarioRespaldo

  @tiempo_maximo_escritura_ms 1_000
  @tiempo_maximo_restauracion_ms 5_000
  @tiempo_maximo_cliente_ms 6_000
  @espera_entre_reintentos_ms 1_000

  # Antes de decidir que es nuevo, se vuelve a mirar :pg cada 50 ms hasta 300 ms (ver
  # tiene_copias_esperando?/2).
  @espera_maxima_copias_ms 300
  @espera_entre_busquedas_copias_ms 50

  def start_link({usuario_id, mail_usuario}) do
    GenServer.start_link(__MODULE__, {usuario_id, mail_usuario},
      name: nombre_del_proceso(usuario_id)
    )
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # Devuelve {:ok, interes_vuelo_id} (el id lo genera el Usuario) o {:error, motivo}.
  def agregar_interes_vuelo(%{
        usuario_id: usuario_id,
        fecha_interes: fecha_interes,
        mes_interes: mes_interes,
        lugar_origen: lugar_origen,
        lugar_destino: lugar_destino
      }) do
    datos_interes = %{
      usuario_id: usuario_id,
      fecha_interes: fecha_interes,
      mes_interes: mes_interes,
      lugar_origen: lugar_origen,
      lugar_destino: lugar_destino
    }

    GenServer.call(
      nombre_del_proceso(usuario_id),
      {:agregar_interes_vuelo, datos_interes},
      @tiempo_maximo_cliente_ms
    )
  end

  # Devuelve :ok, o {:error, motivo}: :no_encontrado si el interés no existe o es de otro usuario,
  # :no_disponible si el usuario se está restaurando.
  # Ojo: la baja no es instantánea para las consultas. El registry borra la entrada de forma
  # asíncrona, así que obtener_intereses_vuelos/1 justo después todavía puede devolverlo.
  def eliminar_interes_vuelo(%{interes_vuelo_id: interes_vuelo_id, usuario_id: usuario_id}) do
    GenServer.call(
      nombre_del_proceso(usuario_id),
      {:eliminar_interes_vuelo, interes_vuelo_id},
      @tiempo_maximo_cliente_ms
    )
  end

  # Devuelve la lista de intereses, o {:error, :no_disponible} si el usuario se está restaurando.
  def obtener_intereses_vuelos(usuario_id) do
    GenServer.call(
      nombre_del_proceso(usuario_id),
      :obtener_intereses_vuelos,
      @tiempo_maximo_cliente_ms
    )
  end

  # El :ok confirma que este usuario se hizo cargo de la coincidencia.
  def notificar_vuelo_coincidente(usuario_id, datos_vuelo) do
    GenServer.call(
      nombre_del_proceso(usuario_id),
      {:notificar_vuelo_coincidente, datos_vuelo},
      @tiempo_maximo_cliente_ms
    )
  end

  # La tarea puede repetir la confirmación si se perdió la respuesta del usuario.
  def finalizar_aviso_oferta(usuario_id, vuelo_id, resultado)
      when resultado in [:aceptado, :oferta_cerrada] do
    GenServer.call(
      nombre_del_proceso(usuario_id),
      {:finalizar_aviso_oferta, vuelo_id, resultado},
      @tiempo_maximo_cliente_ms
    )
  end

  # Devuelve la lista de vuelos coincidentes, o {:error, :no_disponible} si el usuario se está
  # restaurando.
  def obtener_vuelos_coincidentes(usuario_id) do
    GenServer.call(
      nombre_del_proceso(usuario_id),
      :obtener_vuelos_coincidentes,
      @tiempo_maximo_cliente_ms
    )
  end

  # Es un cast: el Vuelo no espera ni depende del Usuario. Si el usuario no existe, el mensaje se
  # pierde sin aviso. Si no se puede guardar, el Usuario lo reintenta cada 1 s.
  # datos_compra: vuelo_nombre, vuelo_origen, vuelo_destino, vuelo_fecha_salida,
  # vuelo_hora_salida y asientos_asignados (%{ventana: n, pasillo: n, centro: n}).
  def notificar_compra_confirmada(usuario_id, datos_compra) do
    GenServer.cast(
      nombre_del_proceso(usuario_id),
      {:notificar_compra_confirmada, datos_compra}
    )
  end

  # Es un cast, igual que notificar_compra_confirmada/2.
  # datos_cancelacion: vuelo_nombre, vuelo_origen, vuelo_destino, vuelo_fecha_salida,
  # vuelo_hora_salida y motivo_cancelacion (:vencio_oferta o :asientos_agotados).
  def notificar_reserva_cancelada(usuario_id, datos_cancelacion) do
    GenServer.cast(
      nombre_del_proceso(usuario_id),
      {:notificar_reserva_cancelada, datos_cancelacion}
    )
  end

  defp nombre_del_proceso(usuario_id) do
    {:via, Horde.Registry, {AlwaysThursday.HordeUsuarioRegistry, usuario_id}}
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks: creación y restauración
  # ---------------------------------------------------------------------------------------------

  # Igual que en Vuelo: con copias, Horde lo está relanzando y restaura; sin copias (después de
  # esperar hasta 300 ms a que :pg se ponga al día), es nuevo.
  def init({usuario_id, mail_usuario}) do
    if tiene_copias_esperando?(usuario_id, @espera_maxima_copias_ms) do
      estado_proceso = %{
        restaurando: true,
        usuario_id: usuario_id,
        usuario: nil,
        avisos_por_guardar: []
      }

      {:ok, estado_proceso, {:continue, :restaurar}}
    else
      crear_usuario_nuevo(usuario_id, mail_usuario)
    end
  end

  def handle_continue(:restaurar, estado_proceso) do
    restaurar(estado_proceso)
  end

  def handle_continue({:encargar_oferta, vuelo_id}, estado_proceso) do
    usuario = estado_proceso.usuario
    encargar_si_pendiente(usuario, vuelo_id)
    {:noreply, estado_proceso}
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks: pedidos
  # ---------------------------------------------------------------------------------------------

  # Mientras restaura, contesta a todo el mismo error que una escritura sin mayoría.
  def handle_call(_pedido, _from, %{restaurando: true} = estado_proceso) do
    {:reply, {:error, :no_disponible}, estado_proceso}
  end

  # start_child espera solo al init del interés; su escaneo (que llama a este Usuario) corre después,
  # en handle_continue, así que no hay deadlock.
  def handle_call({:agregar_interes_vuelo, datos_interes}, _from, estado_proceso) do
    interes_vuelo_id = Uniq.UUID.uuid7()
    datos_interes_con_id = Map.put(datos_interes, :interes_vuelo_id, interes_vuelo_id)

    case HordeInteresVueloSupervisor.start_interes_vuelo(datos_interes_con_id) do
      {:ok, _pid_interes} ->
        {:reply, {:ok, interes_vuelo_id}, estado_proceso}

      {:error, motivo} ->
        {:reply, {:error, motivo}, estado_proceso}
    end
  end

  def handle_call({:eliminar_interes_vuelo, interes_vuelo_id}, _from, estado_proceso) do
    resultado_busqueda =
      Horde.Registry.lookup(AlwaysThursday.HordeInteresVueloRegistry, interes_vuelo_id)

    case resultado_busqueda do
      [{pid_interes, datos_registrados}] ->
        if datos_registrados.usuario_id == estado_proceso.usuario_id do
          resultado_baja = HordeInteresVueloSupervisor.terminar_interes_vuelo(pid_interes)

          case resultado_baja do
            :ok -> {:reply, :ok, estado_proceso}
            # El interés murió entre el lookup y el terminate_child.
            {:error, :not_found} -> {:reply, {:error, :no_encontrado}, estado_proceso}
          end
        else
          # Es de otro usuario: se responde igual que si no existiera.
          {:reply, {:error, :no_encontrado}, estado_proceso}
        end

      [] ->
        {:reply, {:error, :no_encontrado}, estado_proceso}
    end
  end

  def handle_call(:obtener_intereses_vuelos, _from, estado_proceso) do
    # Especificación de búsqueda (match spec) para Horde.Registry.select/2 (mismo formato que
    # Registry.select/2). Cada entrada es {clave, pid, valor}; acá clave = interes_vuelo_id y
    # valor = datos del interés.
    #   patrón:    {:"$1", :_, :"$2"}  -> guarda la clave en $1, ignora el pid, guarda el valor en $2
    #   condición: $2.usuario_id == el usuario de este proceso
    #   resultado: la tupla {$1, $2}
    patron = {:"$1", :_, :"$2"}
    condiciones = [{:==, {:map_get, :usuario_id, :"$2"}, estado_proceso.usuario_id}]
    resultado = [{{:"$1", :"$2"}}]

    entradas_del_usuario =
      Horde.Registry.select(AlwaysThursday.HordeInteresVueloRegistry, [
        {patron, condiciones, resultado}
      ])

    intereses =
      Enum.map(entradas_del_usuario, fn {interes_vuelo_id, datos_interes} ->
        Map.put(datos_interes, :interes_vuelo_id, interes_vuelo_id)
      end)

    {:reply, intereses, estado_proceso}
  end

  # Primero se guarda con quórum; el mail sale solo si se confirmó.
  def handle_call({:notificar_vuelo_coincidente, datos_vuelo}, _from, estado_proceso) do
    usuario = estado_proceso.usuario

    if Map.has_key?(usuario.avisos_de_oferta, datos_vuelo.vuelo_id) do
      {:reply, :ok, estado_proceso}
    else
      mail = armar_mail_vuelo_coincidente(usuario, datos_vuelo)
      aviso = %{estado: :pendiente, mail: mail, fin_oferta: datos_vuelo.vuelo_fin_oferta}
      avisos_actualizados = Map.put(usuario.avisos_de_oferta, datos_vuelo.vuelo_id, aviso)

      usuario_con_aviso = %{
        usuario
        | vuelos_coincidentes: [datos_vuelo | usuario.vuelos_coincidentes],
          avisos_de_oferta: avisos_actualizados
      }

      case escribir_con_quorum(estado_proceso, usuario_con_aviso) do
        {:rechazado, estado_sin_cambios} ->
          {:reply, {:error, :no_disponible}, estado_sin_cambios}

        {:confirmado, estado_confirmado} ->
          {:reply, :ok, estado_confirmado, {:continue, {:encargar_oferta, datos_vuelo.vuelo_id}}}
      end
    end
  end

  def handle_call(:obtener_vuelos_coincidentes, _from, estado_proceso) do
    {:reply, estado_proceso.usuario.vuelos_coincidentes, estado_proceso}
  end

  def handle_call({:finalizar_aviso_oferta, vuelo_id, resultado}, _from, estado_proceso) do
    usuario = estado_proceso.usuario

    case Map.fetch(usuario.avisos_de_oferta, vuelo_id) do
      :error ->
        {:reply, {:error, :no_encontrado}, estado_proceso}

      {:ok, %{estado: estado_actual}}
      when estado_actual == resultado or estado_actual == :aceptado ->
        {:reply, :ok, estado_proceso}

      {:ok, _aviso} ->
        # Si dos tareas terminan fuera de orden, la aceptación de SMTP prevalece sobre el cierre.
        avisos = Map.put(usuario.avisos_de_oferta, vuelo_id, %{estado: resultado})

        case escribir_con_quorum(estado_proceso, %{usuario | avisos_de_oferta: avisos}) do
          {:confirmado, estado_confirmado} -> {:reply, :ok, estado_confirmado}
          {:rechazado, estado_anterior} -> {:reply, {:error, :no_disponible}, estado_anterior}
        end
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks: avisos por cast
  # ---------------------------------------------------------------------------------------------

  def handle_cast({:notificar_compra_confirmada, datos_compra}, estado_proceso) do
    estado_actualizado = procesar_aviso(estado_proceso, {:compra_confirmada, datos_compra})
    {:noreply, estado_actualizado}
  end

  def handle_cast({:notificar_reserva_cancelada, datos_cancelacion}, estado_proceso) do
    estado_actualizado =
      procesar_aviso(estado_proceso, {:reserva_cancelada, datos_cancelacion})

    {:noreply, estado_actualizado}
  end

  def handle_info(:reintentar_restauracion, estado_proceso) do
    restaurar(estado_proceso)
  end

  def handle_info({:encargar_oferta, vuelo_id}, estado_proceso) do
    encargar_si_pendiente(estado_proceso.usuario, vuelo_id)
    {:noreply, estado_proceso}
  end

  # Vuelve a intentar guardar, en orden, los avisos que quedaron pendientes.
  def handle_info(:reintentar_avisos, estado_proceso) do
    if estado_proceso.restaurando do
      Process.send_after(self(), :reintentar_avisos, @espera_entre_reintentos_ms)
      {:noreply, estado_proceso}
    else
      avisos_pendientes = estado_proceso.avisos_por_guardar
      estado_sin_pendientes = %{estado_proceso | avisos_por_guardar: []}

      estado_final =
        Enum.reduce(avisos_pendientes, estado_sin_pendientes, fn aviso, estado_acumulado ->
          procesar_aviso(estado_acumulado, aviso)
        end)

      {:noreply, estado_final}
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Avisos por cast: escribir, y recién ahí mandar el mail
  # ---------------------------------------------------------------------------------------------

  # aviso: {:compra_confirmada, datos_compra} o {:reserva_cancelada, datos_cancelacion}.
  # Si no se puede guardar (restaurando o sin mayoría), queda en avisos_por_guardar y se programa
  # un reintento (solo si no había otros pendientes: si había, ya hay uno programado).
  defp procesar_aviso(estado_proceso, aviso) do
    if estado_proceso.restaurando do
      dejar_aviso_pendiente(estado_proceso, aviso)
    else
      usuario_con_aviso = agregar_aviso_al_usuario(estado_proceso.usuario, aviso)

      case escribir_con_quorum(estado_proceso, usuario_con_aviso) do
        {:confirmado, estado_confirmado} ->
          mail = armar_mail_del_aviso(estado_confirmado.usuario.mail_usuario, aviso)

          # Let it crash: si no se pudo encargar el mail, no hay a quién responderle (es un cast).
          {:ok, _pid_envio} = EnvioMailSupervisor.start_envio(mail)
          estado_confirmado

        {:rechazado, estado_sin_cambios} ->
          dejar_aviso_pendiente(estado_sin_cambios, aviso)
      end
    end
  end

  defp dejar_aviso_pendiente(estado_proceso, aviso) do
    if estado_proceso.avisos_por_guardar == [] do
      Process.send_after(self(), :reintentar_avisos, @espera_entre_reintentos_ms)
    end

    avisos_actualizados = estado_proceso.avisos_por_guardar ++ [aviso]
    %{estado_proceso | avisos_por_guardar: avisos_actualizados}
  end

  defp agregar_aviso_al_usuario(usuario, {:compra_confirmada, datos_compra}) do
    %{usuario | compras_confirmadas: [datos_compra | usuario.compras_confirmadas]}
  end

  defp agregar_aviso_al_usuario(usuario, {:reserva_cancelada, datos_cancelacion}) do
    %{usuario | reservas_canceladas: [datos_cancelacion | usuario.reservas_canceladas]}
  end

  defp encargar_si_pendiente(usuario, vuelo_id) do
    aviso = Map.fetch!(usuario.avisos_de_oferta, vuelo_id)

    if aviso.estado == :pendiente do
      envio = {:oferta, usuario.usuario_id, vuelo_id, aviso.fin_oferta, aviso.mail}
      # El supervisor local puede estar reiniciándose. El aviso ya está guardado con quórum.
      resultado =
        try do
          EnvioMailSupervisor.start_envio(envio)
        catch
          :exit, _motivo -> {:error, :no_disponible}
        end

      case resultado do
        {:ok, _pid_envio} ->
          :ok

        {:error, _motivo} ->
          Process.send_after(self(), {:encargar_oferta, vuelo_id}, @espera_entre_reintentos_ms)
      end
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Creación y restauración
  # ---------------------------------------------------------------------------------------------

  # La vista local de :pg puede estar atrasada (por ejemplo, si Horde relanza el usuario en un nodo
  # recién conectado): si no ve copias, vuelve a mirar cada 50 ms hasta 300 ms antes de concluir que
  # no hay. Si sigue sin verlas, el usuario se trata como nuevo (la ventana se achica, no desaparece).
  # Corre en el init, o sea dentro del supervisor de Horde del nodo: mientras espera, ese
  # supervisor no atiende a nadie más. Un usuario realmente nuevo siempre espera los 300 ms.
  defp tiene_copias_esperando?(usuario_id, tiempo_restante_ms) do
    cond do
      UsuarioRespaldo.tiene_copias?(usuario_id) ->
        true

      tiempo_restante_ms <= 0 ->
        false

      true ->
        Process.sleep(@espera_entre_busquedas_copias_ms)

        tiene_copias_esperando?(
          usuario_id,
          tiempo_restante_ms - @espera_entre_busquedas_copias_ms
        )
    end
  end

  defp crear_usuario_nuevo(usuario_id, mail_usuario) do
    usuario_inicial = %{
      usuario_id: usuario_id,
      mail_usuario: mail_usuario,
      avisos_de_oferta: %{},
      vuelos_coincidentes: [],
      compras_confirmadas: [],
      reservas_canceladas: [],
      # {época, nodo, contador}: la creación es la primera escritura de la época 1.
      version: {1, node(), 1}
    }

    nodos_conectados = [node() | Node.list()]

    nodos_con_copia =
      UsuarioRespaldo.crear_copias_en_nodos(
        usuario_id,
        usuario_inicial,
        nodos_conectados,
        @tiempo_maximo_escritura_ms
      )

    if hay_mayoria?(nodos_con_copia) do
      estado_proceso = %{
        restaurando: false,
        usuario_id: usuario_id,
        usuario: usuario_inicial,
        avisos_por_guardar: []
      }

      {:ok, estado_proceso}
    else
      {:stop, :no_disponible}
    end
  end

  defp restaurar(estado_proceso) do
    usuario_id = estado_proceso.usuario_id
    estados_leidos = UsuarioRespaldo.leer_copias(usuario_id, @tiempo_maximo_restauracion_ms)

    nodos_que_contestaron =
      Enum.uniq(Enum.map(estados_leidos, fn {nodo, _estado_usuario} -> nodo end))

    if hay_mayoria?(length(nodos_que_contestaron)) do
      usuario_mas_reciente = UsuarioRespaldo.estado_mas_reciente(estados_leidos)
      {epoca_mas_alta, _nodo, _contador} = usuario_mas_reciente.version
      usuario_restaurado = %{usuario_mas_reciente | version: {epoca_mas_alta + 1, node(), 0}}

      Enum.each(usuario_restaurado.avisos_de_oferta, fn {vuelo_id, aviso} ->
        if aviso.estado == :pendiente do
          send(self(), {:encargar_oferta, vuelo_id})
        end
      end)

      {:noreply, %{estado_proceso | restaurando: false, usuario: usuario_restaurado}}
    else
      Process.send_after(self(), :reintentar_restauracion, @espera_entre_reintentos_ms)
      {:noreply, estado_proceso}
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Escritura con quórum (igual que en Vuelo)
  # ---------------------------------------------------------------------------------------------

  defp escribir_con_quorum(estado_proceso, usuario_cambiado) do
    {epoca, nodo, contador} = estado_proceso.usuario.version
    version_nueva = {epoca, nodo, contador + 1}
    usuario_con_version = %{usuario_cambiado | version: version_nueva}

    nodos_que_guardaron =
      UsuarioRespaldo.guardar_en_copias(
        estado_proceso.usuario_id,
        usuario_con_version,
        @tiempo_maximo_escritura_ms
      )

    if hay_mayoria?(nodos_que_guardaron) do
      {:confirmado, %{estado_proceso | usuario: usuario_con_version}}
    else
      usuario_sin_cambios = %{estado_proceso.usuario | version: version_nueva}
      {:rechazado, %{estado_proceso | usuario: usuario_sin_cambios}}
    end
  end

  # Igual que en Vuelo: la lista de miembros se le pide al registry, no al supervisor Horde (que
  # ejecuta el init de este proceso y se bloquearía).
  defp hay_mayoria?(cantidad_de_nodos) do
    miembros = Horde.Cluster.members(AlwaysThursday.HordeUsuarioRegistry)
    cantidad_de_nodos > div(length(miembros), 2)
  end

  # ---------------------------------------------------------------------------------------------
  # Armado de mails (solo texto, una línea por dato, fechas y horas en ISO)
  # ---------------------------------------------------------------------------------------------

  defp armar_mail_vuelo_coincidente(usuario, datos_vuelo) do
    mail =
      armar_mail(
        usuario.mail_usuario,
        "Apareció un vuelo que coincide con tu interés",
        [
          "Origen: #{datos_vuelo.vuelo_origen}",
          "Destino: #{datos_vuelo.vuelo_destino}",
          "Fecha de salida: #{Date.to_iso8601(datos_vuelo.vuelo_fecha_salida)}",
          "Hora de salida: #{Time.to_iso8601(datos_vuelo.vuelo_hora_salida)}",
          "Vuelo: #{datos_vuelo.vuelo_nombre}"
        ]
      )

    clave_idempotencia = "oferta/#{usuario.usuario_id}/#{datos_vuelo.vuelo_id}"
    Swoosh.Email.header(mail, "Resend-Idempotency-Key", clave_idempotencia)
  end

  defp armar_mail_del_aviso(mail_usuario, {:compra_confirmada, datos_compra}) do
    asientos = datos_compra.asientos_asignados

    armar_mail(
      mail_usuario,
      "Compra confirmada: vuelo #{datos_compra.vuelo_nombre}",
      lineas_datos_vuelo(datos_compra) ++
        [
          "Ventana: #{asientos.ventana}",
          "Pasillo: #{asientos.pasillo}",
          "Centro: #{asientos.centro}"
        ]
    )
  end

  defp armar_mail_del_aviso(mail_usuario, {:reserva_cancelada, datos_cancelacion}) do
    texto_motivo =
      case datos_cancelacion.motivo_cancelacion do
        :vencio_oferta -> "Venció el tiempo de oferta"
        :asientos_agotados -> "Se vendieron todos los asientos"
      end

    armar_mail(
      mail_usuario,
      "Tu reserva fue cancelada: vuelo #{datos_cancelacion.vuelo_nombre}",
      ["Motivo: #{texto_motivo}"] ++ lineas_datos_vuelo(datos_cancelacion)
    )
  end

  defp lineas_datos_vuelo(datos) do
    [
      "Vuelo: #{datos.vuelo_nombre}",
      "Origen: #{datos.vuelo_origen}",
      "Destino: #{datos.vuelo_destino}",
      "Fecha de salida: #{Date.to_iso8601(datos.vuelo_fecha_salida)}",
      "Hora de salida: #{Time.to_iso8601(datos.vuelo_hora_salida)}"
    ]
  end

  defp armar_mail(mail_destino, asunto, lineas_cuerpo) do
    direccion_desde = Application.fetch_env!(:always_thursday, :smtp_from)
    cuerpo = Enum.join(lineas_cuerpo, "\n")

    mail = Swoosh.Email.new()
    mail_con_from = Swoosh.Email.from(mail, direccion_desde)
    mail_con_to = Swoosh.Email.to(mail_con_from, mail_destino)
    mail_con_asunto = Swoosh.Email.subject(mail_con_to, asunto)
    Swoosh.Email.text_body(mail_con_asunto, cuerpo)
  end
end
