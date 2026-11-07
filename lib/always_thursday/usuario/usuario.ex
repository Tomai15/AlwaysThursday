defmodule AlwaysThursday.Usuario.Usuario do
  @moduledoc """
  Proceso de un usuario. Crea, lista y elimina sus intereses de vuelo, y guarda los vuelos
  coincidentes que le avisan esos intereses.

  También es quien se comunica con la persona: arma los mails (vuelo coincidente, compra
  confirmada, reserva cancelada) y los encarga a `EnvioMailSupervisor`, y guarda un registro de
  cada aviso en su estado.

  Tiene un gemelo, `AlwaysThursday.Usuario.UsuarioRespaldo`, con una copia de su estado completo.
  Si el usuario crashea, al volver recupera el estado de ahí.
  """
  use GenServer

  alias AlwaysThursday.EnvioMail.EnvioMailSupervisor
  alias AlwaysThursday.InteresVuelo.InteresVueloSupervisor
  alias AlwaysThursday.Usuario.UsuarioRespaldo
  alias AlwaysThursday.Usuario.UsuarioRespaldoSupervisor

  # Espera entre intentos si el Registry o el supervisor de respaldos se están reiniciando.
  @espera_entre_intentos_respaldo_ms 100

  def start_link({usuario_id, mail_usuario}) do
    GenServer.start_link(__MODULE__, {usuario_id, mail_usuario},
      name: {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}}
    )
  end

  def init({usuario_id, mail_usuario}) do
    case buscar_respaldo(usuario_id) do
      # Ya tenía respaldo: el usuario se cayó y el supervisor lo volvió a levantar.
      {:ok, pid_respaldo} ->
        estado_restaurado = UsuarioRespaldo.obtener_estado(usuario_id)
        Process.monitor(pid_respaldo)
        {:ok, estado_restaurado}

      # Usuario nuevo, o se perdieron usuario y respaldo a la vez: arranca de cero.
      :sin_respaldo ->
        estado_inicial = %{
          usuario_id: usuario_id,
          mail_usuario: mail_usuario,
          vuelos_coincidentes: [],
          compras_confirmadas: [],
          reservas_canceladas: []
        }

        crear_respaldo(estado_inicial)
        {:ok, estado_inicial}
    end
  end

  # Devuelve {:ok, interes_vuelo_id}; el id lo genera el Usuario.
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
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:agregar_interes_vuelo, datos_interes}
    )
  end

  # Devuelve :ok, o {:error, :no_encontrado} si el interés no existe o es de otro usuario.
  # Ojo: la baja no es instantánea para las consultas. El Registry borra la entrada cuando procesa
  # el EXIT del interés, de forma asíncrona, así que obtener_intereses_vuelos/1 justo después
  # todavía puede devolverlo.
  def eliminar_interes_vuelo(%{interes_vuelo_id: interes_vuelo_id, usuario_id: usuario_id}) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:eliminar_interes_vuelo, interes_vuelo_id}
    )
  end

  def obtener_intereses_vuelos(usuario_id) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      :obtener_intereses_vuelos
    )
  end

  # Es un call: si el usuario no existe o no responde, el interés que avisa crashea.
  def notificar_vuelo_coincidente(usuario_id, datos_vuelo) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:notificar_vuelo_coincidente, datos_vuelo}
    )
  end

  def obtener_vuelos_coincidentes(usuario_id) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      :obtener_vuelos_coincidentes
    )
  end

  # Es un cast: el Vuelo no espera ni depende del Usuario. Si el usuario no existe, el mensaje se
  # pierde sin aviso.
  # datos_compra: vuelo_nombre, vuelo_origen, vuelo_destino, vuelo_fecha_salida,
  # vuelo_hora_salida y asientos_asignados (%{ventana: n, pasillo: n, centro: n}).
  def notificar_compra_confirmada(usuario_id, datos_compra) do
    GenServer.cast(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:notificar_compra_confirmada, datos_compra}
    )
  end

  # Es un cast, igual que notificar_compra_confirmada/2.
  # datos_cancelacion: vuelo_nombre, vuelo_origen, vuelo_destino, vuelo_fecha_salida,
  # vuelo_hora_salida y motivo_cancelacion (:vencio_oferta o :asientos_agotados).
  def notificar_reserva_cancelada(usuario_id, datos_cancelacion) do
    GenServer.cast(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:notificar_reserva_cancelada, datos_cancelacion}
    )
  end

  # start_child espera solo al init del interés; su escaneo (que llama a este Usuario) corre después,
  # en handle_continue, así que no hay deadlock.
  def handle_call({:agregar_interes_vuelo, datos_interes}, _from, estado) do
    interes_vuelo_id = Uniq.UUID.uuid7()
    datos_interes_con_id = Map.put(datos_interes, :interes_vuelo_id, interes_vuelo_id)

    case InteresVueloSupervisor.start_interes_vuelo(datos_interes_con_id) do
      {:ok, _pid_interes} ->
        {:reply, {:ok, interes_vuelo_id}, estado}

      {:error, motivo} ->
        {:reply, {:error, motivo}, estado}
    end
  end

  def handle_call({:eliminar_interes_vuelo, interes_vuelo_id}, _from, estado) do
    resultado_busqueda = Registry.lookup(AlwaysThursday.InteresVueloRegistry, interes_vuelo_id)

    case resultado_busqueda do
      [{pid_interes, datos_registrados}] ->
        if datos_registrados.usuario_id == estado.usuario_id do
          resultado_baja = DynamicSupervisor.terminate_child(InteresVueloSupervisor, pid_interes)

          case resultado_baja do
            :ok -> {:reply, :ok, estado}
            # El interés murió entre el lookup y el terminate_child.
            {:error, :not_found} -> {:reply, {:error, :no_encontrado}, estado}
          end
        else
          # Es de otro usuario: se responde igual que si no existiera.
          {:reply, {:error, :no_encontrado}, estado}
        end

      [] ->
        {:reply, {:error, :no_encontrado}, estado}
    end
  end

  def handle_call(:obtener_intereses_vuelos, _from, estado) do
    # Especificación de búsqueda (match spec) para Registry.select/2. Cada entrada del registry
    # es {clave, pid, valor}; acá clave = interes_vuelo_id y valor = datos del interés.
    #   patrón:    {:"$1", :_, :"$2"}  -> guarda la clave en $1, ignora el pid, guarda el valor en $2
    #   condición: $2.usuario_id == el usuario de este proceso
    #   resultado: la tupla {$1, $2}
    patron = {:"$1", :_, :"$2"}
    condiciones = [{:==, {:map_get, :usuario_id, :"$2"}, estado.usuario_id}]
    resultado = [{{:"$1", :"$2"}}]

    entradas_del_usuario =
      Registry.select(AlwaysThursday.InteresVueloRegistry, [{patron, condiciones, resultado}])

    intereses =
      Enum.map(entradas_del_usuario, fn {interes_vuelo_id, datos_interes} ->
        Map.put(datos_interes, :interes_vuelo_id, interes_vuelo_id)
      end)

    {:reply, intereses, estado}
  end

  def handle_call({:notificar_vuelo_coincidente, datos_vuelo}, _from, estado) do
    mail =
      armar_mail(
        estado.mail_usuario,
        "Apareció un vuelo que coincide con tu interés",
        [
          "Origen: #{datos_vuelo.vuelo_origen}",
          "Destino: #{datos_vuelo.vuelo_destino}",
          "Fecha de salida: #{Date.to_iso8601(datos_vuelo.vuelo_fecha_salida)}",
          "Hora de salida: #{Time.to_iso8601(datos_vuelo.vuelo_hora_salida)}",
          "Vuelo: #{datos_vuelo.vuelo_nombre}"
        ]
      )

    # Primero se encarga el Task. El :ok de este call significa eso, no que el SMTP ya haya contestado.
    case EnvioMailSupervisor.start_envio(mail) do
      {:ok, _pid_envio} ->
        vuelos_actualizados = [datos_vuelo | estado.vuelos_coincidentes]
        nuevo_estado = %{estado | vuelos_coincidentes: vuelos_actualizados}
        UsuarioRespaldo.guardar_estado(estado.usuario_id, nuevo_estado)
        {:reply, :ok, nuevo_estado}

      {:error, motivo} ->
        {:reply, {:error, motivo}, estado}
    end
  end

  def handle_call(:obtener_vuelos_coincidentes, _from, estado) do
    {:reply, estado.vuelos_coincidentes, estado}
  end

  def handle_cast({:notificar_compra_confirmada, datos_compra}, estado) do
    asientos = datos_compra.asientos_asignados

    mail =
      armar_mail(
        estado.mail_usuario,
        "Compra confirmada: vuelo #{datos_compra.vuelo_nombre}",
        lineas_datos_vuelo(datos_compra) ++
          [
            "Ventana: #{asientos.ventana}",
            "Pasillo: #{asientos.pasillo}",
            "Centro: #{asientos.centro}"
          ]
      )

    # Let it crash: si no se pudo encargar el mail, no hay a quién responderle (es un cast).
    # El Usuario se reinicia y pierde su historial de avisos.
    {:ok, _pid_envio} = EnvioMailSupervisor.start_envio(mail)

    compras_actualizadas = [datos_compra | estado.compras_confirmadas]
    nuevo_estado = %{estado | compras_confirmadas: compras_actualizadas}
    UsuarioRespaldo.guardar_estado(estado.usuario_id, nuevo_estado)
    {:noreply, nuevo_estado}
  end

  def handle_cast({:notificar_reserva_cancelada, datos_cancelacion}, estado) do
    texto_motivo =
      case datos_cancelacion.motivo_cancelacion do
        :vencio_oferta -> "Venció el tiempo de oferta"
        :asientos_agotados -> "Se vendieron todos los asientos"
      end

    mail =
      armar_mail(
        estado.mail_usuario,
        "Tu reserva fue cancelada: vuelo #{datos_cancelacion.vuelo_nombre}",
        ["Motivo: #{texto_motivo}"] ++ lineas_datos_vuelo(datos_cancelacion)
      )

    # Let it crash, igual que en la compra confirmada.
    {:ok, _pid_envio} = EnvioMailSupervisor.start_envio(mail)

    cancelaciones_actualizadas = [datos_cancelacion | estado.reservas_canceladas]
    nuevo_estado = %{estado | reservas_canceladas: cancelaciones_actualizadas}
    UsuarioRespaldo.guardar_estado(estado.usuario_id, nuevo_estado)
    {:noreply, nuevo_estado}
  end

  # El único proceso que monitorea el Usuario es su respaldo. Si se cayó, se crea uno nuevo con el
  # estado actual.
  def handle_info({:DOWN, _referencia_monitor, :process, _pid_respaldo, _motivo}, estado) do
    crear_respaldo(estado)
    {:noreply, estado}
  end

  # ---------------------------------------------------------------------------------------------
  # Respaldo
  # ---------------------------------------------------------------------------------------------

  # Igual que en Vuelo: si el Registry de respaldos se está reiniciando, espera y vuelve a buscar.
  defp buscar_respaldo(usuario_id) do
    resultado =
      try do
        UsuarioRespaldo.buscar(usuario_id)
      rescue
        ArgumentError -> :registro_no_disponible
      end

    case resultado do
      :registro_no_disponible ->
        Process.sleep(@espera_entre_intentos_respaldo_ms)
        buscar_respaldo(usuario_id)

      encontrado_o_no ->
        encontrado_o_no
    end
  end

  # Igual que en Vuelo: si el supervisor de respaldos no está, espera y reintenta, sin límite.
  defp crear_respaldo(estado) do
    resultado =
      try do
        UsuarioRespaldoSupervisor.start_respaldo(estado.usuario_id, estado)
      catch
        :exit, _motivo -> :supervisor_no_disponible
      end

    case resultado do
      {:ok, pid_respaldo} ->
        Process.monitor(pid_respaldo)

      _no_se_pudo_crear ->
        Process.sleep(@espera_entre_intentos_respaldo_ms)
        crear_respaldo(estado)
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Armado de mails (solo texto, una línea por dato, fechas y horas en ISO)
  # ---------------------------------------------------------------------------------------------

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
