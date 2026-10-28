defmodule AlwaysThursday.Vuelo do
  @moduledoc """
  Proceso de un vuelo. Se crea a demanda.
  """
  use GenServer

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

  # API del cliente: el resto del sistema pide los datos del vuelo con esta función, sin conocer
  # el mensaje :get_status ni cómo se encuentra el proceso.
  def obtener_datos(vuelo_id) do
    GenServer.call({:via, Registry, {AlwaysThursday.VueloRegistry, vuelo_id}}, :get_status)
  end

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
        vuelo_asiento_centro: vuelo_asiento_centro
      }) do
    IO.puts("Vuelo #{vuelo_nombre} iniciado")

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
       vuelo_asiento_centro: vuelo_asiento_centro
     }, {:continue, :publicar}}
  end

  # Se publica en handle_continue para no bloquear a quien crea el vuelo.
  # Si el vuelo se reinicia vuelve a publicar; los intereses deduplican por vuelo_id.
  def handle_continue(:publicar, status) do
    Phoenix.PubSub.broadcast(
      AlwaysThursday.PubSub,
      topico(status.vuelo_origen, status.vuelo_destino, status.vuelo_fecha_salida),
      {:vuelo_creado, status}
    )

    {:noreply, status}
  end

  def handle_call(:get_status, _from, status) do
    {:reply, status, status}
  end

  # Mismo formato que InteresVuelo: "ORIGEN:DESTINO:AAAA-MM".
  defp topico(origen, destino, %Date{year: anio, month: mes}) do
    "#{origen}:#{destino}:#{anio}-#{String.pad_leading(Integer.to_string(mes), 2, "0")}"
  end
end
