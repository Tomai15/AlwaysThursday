defmodule AlwaysThursday.Usuario.Usuario do
  @moduledoc """
  Proceso de un usuario. Crea, lista y elimina sus intereses de vuelo, y guarda los vuelos
  coincidentes que le avisan esos intereses.
  """
  use GenServer

  alias AlwaysThursday.EnvioMail.EnvioMailSupervisor
  alias AlwaysThursday.InteresVuelo.InteresVueloSupervisor

  def start_link({usuario_id, mail_usuario}) do
    GenServer.start_link(__MODULE__, {usuario_id, mail_usuario},
      name: {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}}
    )
  end

  def init({usuario_id, mail_usuario}) do
    estado_inicial = %{
      usuario_id: usuario_id,
      mail_usuario: mail_usuario,
      vuelos_coincidentes: []
    }

    {:ok, estado_inicial}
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
    datos_envio = %{
      mail_usuario: estado.mail_usuario,
      vuelo_nombre: datos_vuelo.vuelo_nombre,
      vuelo_origen: datos_vuelo.vuelo_origen,
      vuelo_destino: datos_vuelo.vuelo_destino,
      vuelo_fecha_salida: datos_vuelo.vuelo_fecha_salida,
      vuelo_hora_salida: datos_vuelo.vuelo_hora_salida
    }

    # Primero se encarga el Task. El :ok de este call significa eso, no que el SMTP ya haya contestado.
    case EnvioMailSupervisor.start_envio(datos_envio) do
      {:ok, _pid_envio} ->
        vuelos_actualizados = [datos_vuelo | estado.vuelos_coincidentes]
        nuevo_estado = %{estado | vuelos_coincidentes: vuelos_actualizados}
        {:reply, :ok, nuevo_estado}

      {:error, motivo} ->
        {:reply, {:error, motivo}, estado}
    end
  end

  def handle_call(:obtener_vuelos_coincidentes, _from, estado) do
    {:reply, estado.vuelos_coincidentes, estado}
  end
end
