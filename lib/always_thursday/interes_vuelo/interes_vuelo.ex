defmodule AlwaysThursday.InteresVuelo.InteresVuelo do
  use GenServer

  alias AlwaysThursday.Usuario.Usuario

  def start_link(
        %{
          interes_vuelo_id: interes_vuelo_id,
          usuario_id: _usuario_id,
          fecha_interes: _fecha_interes,
          mes_interes: _mes_interes,
          lugar_origen: _lugar_origen,
          lugar_destino: _lugar_destino
        } = args
      ) do
    GenServer.start_link(__MODULE__, args,
      name: {:via, Registry, {AlwaysThursday.InteresVueloRegistry, interes_vuelo_id}}
    )
  end

  # Primero se suscribe y después escanea: así ningún vuelo creado en el medio se pierde.
  # El costo es que un vuelo puede llegar dos veces, por eso vuelos_notificados.
  def init(args) do
    Phoenix.PubSub.subscribe(AlwaysThursday.PubSub, topico(args))
    {:ok, Map.put(args, :vuelos_notificados, MapSet.new()), {:continue, :escanear}}
  end

  def handle_continue(:escanear, estado) do
    estado =
      AlwaysThursday.VueloRegistry
      |> Registry.select([
        {{:_, :"$1", {estado.lugar_origen, estado.lugar_destino}}, [], [:"$1"]}
      ])
      |> Enum.map(&GenServer.call(&1, :get_status))
      |> Enum.reduce(estado, &procesar/2)

    {:noreply, estado}
  end

  def handle_info({:vuelo_creado, vuelo}, estado) do
    {:noreply, procesar(vuelo, estado)}
  end

  defp procesar(vuelo, estado) do
    if coincide?(estado, vuelo) and not MapSet.member?(estado.vuelos_notificados, vuelo.vuelo_id) do
      :ok = Usuario.notificar_vuelo_coincidente(estado.usuario_id, vuelo)
      %{estado | vuelos_notificados: MapSet.put(estado.vuelos_notificados, vuelo.vuelo_id)}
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
