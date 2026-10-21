defmodule AlwaysThursday.Vuelo.Supervisor do
  @moduledoc """
  Supervisor de los procesos `AlwaysThursday.Vuelo`.
  """
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(args) do
    # one for one: si un proceso termina, se inicia uno nuevo
    # one for all: si un proceso termina, se terminan todos los procesos
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  def start_vuelo(%{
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
    DynamicSupervisor.start_child(
      __MODULE__,
      {AlwaysThursday.Vuelo,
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
       }}
    )
  end
end
