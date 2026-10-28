defmodule AlwaysThursday.InteresVuelo.InteresVuelo do
  use GenServer

  alias AlwaysThursday.Usuario.Usuario

  # El valor en el Registry permite que el Usuario liste sus intereses sin consultar a cada proceso.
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
      name: {:via, Registry, {AlwaysThursday.InteresVueloRegistry, interes_vuelo_id, valor}}
    )
  end

  # Primero se suscribe y después escanea: así ningún vuelo creado en el medio se pierde.
  # El costo es que un vuelo puede llegar dos veces, por eso vuelos_notificados.
  def init(args) do
    Phoenix.PubSub.subscribe(AlwaysThursday.PubSub, topico(args))
    {:ok, Map.put(args, :vuelos_notificados, MapSet.new()), {:continue, :escanear}}
  end

  def handle_continue(:escanear, estado) do
    # Match spec: de cada entrada {vuelo_id, pid, {origen, destino}} se queda con el vuelo_id ($1)
    # de los vuelos cuya ruta es la de este interés.
    ruta_del_interes = {estado.lugar_origen, estado.lugar_destino}
    patron = {:"$1", :_, ruta_del_interes}
    condiciones = []
    resultado = [:"$1"]

    ids_vuelos_de_la_ruta =
      Registry.select(AlwaysThursday.VueloRegistry, [{patron, condiciones, resultado}])

    vuelos_de_la_ruta =
      Enum.map(ids_vuelos_de_la_ruta, fn vuelo_id ->
        AlwaysThursday.Vuelo.obtener_datos(vuelo_id)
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

  defp procesar(vuelo, estado) do
    ya_notificado = MapSet.member?(estado.vuelos_notificados, vuelo.vuelo_id)

    if coincide?(estado, vuelo) and not ya_notificado do
      :ok = Usuario.notificar_vuelo_coincidente(estado.usuario_id, vuelo)
      vuelos_notificados_actualizados = MapSet.put(estado.vuelos_notificados, vuelo.vuelo_id)
      %{estado | vuelos_notificados: vuelos_notificados_actualizados}
    else
      estado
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
