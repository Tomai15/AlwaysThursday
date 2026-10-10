defmodule AlwaysThursday.Vuelo do
  @moduledoc """
  Proceso de un vuelo. Se crea a demanda.
  """
  use GenServer

  def start_link(%{vuelo_id: vuelo_id} = args) do
    GenServer.start_link(__MODULE__, args, name: {:via, Registry, {AlwaysThursday.VueloRegistry, vuelo_id}})
  end


  def init(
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
    }
  ) do
    IO.puts "Vuelo #{vuelo_nombre} iniciado"
    {:ok, %{
      vuelo_id: vuelo_id,
      vuelo_nombre: vuelo_nombre,
      vuelo_avion: vuelo_avion,
      vuelo_origen: vuelo_origen,
      vuelo_destino: vuelo_destino,
      vuelo_fecha_salida: vuelo_fecha_salida,
      vuelo_fecha_llegada: vuelo_fecha_llegada,
    }}
  end

  def handle_call(:get_status, _from, status) do
    {:reply, status, status}
  end

end
