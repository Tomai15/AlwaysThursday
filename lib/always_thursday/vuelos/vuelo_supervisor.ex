defmodule AlwaysThursday.Vuelo.Supervisor do
  @moduledoc """
  Supervisor de los procesos `AlwaysThursday.Vuelo`.
  """
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    # one for one: si un proceso termina, se inicia uno nuevo
    # one for all: si un proceso termina, se terminan todos los procesos
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  # El id lo genera el sistema. Devuelve {:ok, vuelo_id}.
  def start_vuelo(%{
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
    vuelo_id = Uniq.UUID.uuid7()

    datos_vuelo = %{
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
    }

    case DynamicSupervisor.start_child(__MODULE__, {AlwaysThursday.Vuelo, datos_vuelo}) do
      {:ok, _pid_vuelo} -> {:ok, vuelo_id}
      {:error, motivo} -> {:error, motivo}
    end
  end
end
