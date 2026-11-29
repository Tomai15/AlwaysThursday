defmodule AlwaysThursday.InteresVuelo.InteresVuelo do
  @moduledoc """
  Interés de un usuario en una ruta (y fecha o mes). Se suscribe al tópico de su ruta y avisa al
  `Usuario` de cada vuelo que coincide. Hay uno solo por interés en el cluster: lo ubica Horde
  (`AlwaysThursday.HordeInteresVueloSupervisor`). No tiene copias: si Horde lo relanza, arranca con
  sus argumentos y `vuelos_notificados` vacío. El usuario reconoce el vuelo si vuelve a recibirlo.

  Si el `Usuario` contesta error (por ejemplo, está restaurando), el aviso queda en
  `avisos_pendientes` (`%{vuelo_id => datos_del_vuelo}`) y se reintenta cada 1 s; recién cuando el
  `Usuario` lo acepta, el vuelo pasa a `vuelos_notificados`. Si el `call` al `Usuario` sale (timeout
  o `noproc`), el interés crashea (let it crash) y el escaneo al reiniciarse reenvía el aviso.
  """
  use GenServer

  alias AlwaysThursday.Usuario.Usuario

  @espera_entre_reintentos_ms 1_000

  # El valor en el registry permite que el Usuario liste sus intereses sin consultar a cada proceso.
  def start_link(
        %{
          interes_vuelo_id: interes_vuelo_id,
          usuario_id: usuario_id,
          fecha_interes: fecha_interes,
          mes_interes: mes_interes,
          lugar_origen: lugar_origen,
          lugar_destino: lugar_destino
        } = args
      ) do
    valor = %{
      usuario_id: usuario_id,
      lugar_origen: lugar_origen,
      lugar_destino: lugar_destino,
      fecha_interes: fecha_interes,
      mes_interes: mes_interes
    }

    GenServer.start_link(__MODULE__, args,
      name:
        {:via, Horde.Registry,
         {AlwaysThursday.HordeInteresVueloRegistry, interes_vuelo_id, valor}}
    )
  end

  # Primero se suscribe y después escanea: así ningún vuelo creado en el medio se pierde.
  # El costo es que un vuelo puede llegar dos veces, por eso vuelos_notificados.
  def init(args) do
    Phoenix.PubSub.subscribe(AlwaysThursday.PubSub, topico(args))
    estado_con_notificados = Map.put(args, :vuelos_notificados, MapSet.new())
    estado_inicial = Map.put(estado_con_notificados, :avisos_pendientes, %{})
    {:ok, estado_inicial, {:continue, :escanear}}
  end

  def handle_continue(:escanear, estado) do
    # Match spec: de cada entrada {vuelo_id, pid, {origen, destino}} se queda con el vuelo_id ($1)
    # de los vuelos cuya ruta es la de este interés.
    ruta_del_interes = {estado.lugar_origen, estado.lugar_destino}
    patron = {:"$1", :_, ruta_del_interes}
    condiciones = []
    resultado = [:"$1"]

    ids_vuelos_de_la_ruta =
      Horde.Registry.select(AlwaysThursday.HordeVueloRegistry, [{patron, condiciones, resultado}])

    # Se saltean los vuelos que contestan error (por ejemplo, están restaurando). Si un vuelo no
    # contesta (noproc, timeout), el call sale y el interés crashea: let it crash.
    vuelos_de_la_ruta =
      Enum.flat_map(ids_vuelos_de_la_ruta, fn vuelo_id ->
        case AlwaysThursday.Vuelo.obtener_datos(vuelo_id) do
          {:ok, datos_vuelo} -> [datos_vuelo]
          {:error, _motivo} -> []
        end
      end)

    # Procesa cada vuelo pasando el estado actualizado al siguiente.
    estado_final =
      Enum.reduce(vuelos_de_la_ruta, estado, fn vuelo, estado_acumulado ->
        procesar(vuelo, estado_acumulado)
      end)

    {:noreply, estado_final}
  end

  def handle_info({:vuelo_creado, vuelo}, estado) do
    {:noreply, procesar(vuelo, estado)}
  end

  # Reintenta los avisos que el Usuario rechazó. Los que sigue rechazando quedan para el próximo
  # intento.
  def handle_info(:reintentar_avisos, estado) do
    avisos_a_reintentar = estado.avisos_pendientes
    estado_sin_pendientes = %{estado | avisos_pendientes: %{}}

    estado_final =
      Enum.reduce(avisos_a_reintentar, estado_sin_pendientes, fn {_vuelo_id, vuelo},
                                                                 estado_acumulado ->
        avisar_al_usuario(vuelo, estado_acumulado)
      end)

    {:noreply, estado_final}
  end

  defp procesar(vuelo, estado) do
    ya_notificado = MapSet.member?(estado.vuelos_notificados, vuelo.vuelo_id)
    ya_pendiente = Map.has_key?(estado.avisos_pendientes, vuelo.vuelo_id)

    if coincide?(estado, vuelo) and not ya_notificado and not ya_pendiente do
      avisar_al_usuario(vuelo, estado)
    else
      estado
    end
  end

  # Si el Usuario acepta el aviso, el vuelo queda notificado. Si contesta error, queda pendiente y
  # se programa un reintento (solo si no había otros pendientes: si había, ya hay uno programado).
  defp avisar_al_usuario(vuelo, estado) do
    case Usuario.notificar_vuelo_coincidente(estado.usuario_id, vuelo) do
      :ok ->
        vuelos_notificados_actualizados = MapSet.put(estado.vuelos_notificados, vuelo.vuelo_id)
        %{estado | vuelos_notificados: vuelos_notificados_actualizados}

      {:error, _motivo} ->
        if estado.avisos_pendientes == %{} do
          Process.send_after(self(), :reintentar_avisos, @espera_entre_reintentos_ms)
        end

        avisos_actualizados = Map.put(estado.avisos_pendientes, vuelo.vuelo_id, vuelo)
        %{estado | avisos_pendientes: avisos_actualizados}
    end
  end

  # fecha_interes y mes_interes son opcionales (nil = no se mira); si vienen ambos, tienen que coincidir ambos.
  defp coincide?(interes, vuelo) do
    salida = vuelo.vuelo_fecha_salida

    interes.lugar_origen == vuelo.vuelo_origen and
      interes.lugar_destino == vuelo.vuelo_destino and
      (is_nil(interes.fecha_interes) or Date.compare(interes.fecha_interes, salida) == :eq) and
      (is_nil(interes.mes_interes) or interes.mes_interes == {salida.year, salida.month})
  end

  # Mismo formato que Vuelo: "ORIGEN:DESTINO:AAAA-MM".
  defp topico(%{lugar_origen: origen, lugar_destino: destino} = args) do
    {anio, mes} = mes_del_topico(args)
    "#{origen}:#{destino}:#{anio}-#{String.pad_leading(Integer.to_string(mes), 2, "0")}"
  end

  defp mes_del_topico(%{mes_interes: {anio, mes}}), do: {anio, mes}
  defp mes_del_topico(%{fecha_interes: %Date{year: anio, month: mes}}), do: {anio, mes}
end
