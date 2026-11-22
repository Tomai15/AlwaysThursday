defmodule AlwaysThursday.HordeVueloSupervisor do
  @moduledoc """
  Supervisor distribuido (Horde) de los `AlwaysThursday.Vuelo`. Hay un miembro en cada nodo y entre
  todos reparten los vuelos: cada vuelo corre en un solo nodo del cluster.

  - Miembros: la lista fija de la config (`:miembros_cluster`).
  - `UniformQuorumDistribution`: el lado en minoría de una partición no crea ni relanza vuelos.
  - `process_redistribution: :active`: si vuelve o se suma un nodo, Horde le mueve los vuelos que
    le corresponden (cada vuelo movido pasa por una restauración).
  - Presupuesto de reinicios prácticamente sin límite (10 000 en 1 s): si se agotara, caería todo
    el Horde de vuelos del nodo, con los vuelos sanos incluidos.
  """
  use Horde.DynamicSupervisor

  def start_link(args) do
    Horde.DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    nodos_miembros = Application.fetch_env!(:always_thursday, :miembros_cluster)

    miembros =
      Enum.map(nodos_miembros, fn nodo -> {__MODULE__, nodo} end)

    Horde.DynamicSupervisor.init(
      strategy: :one_for_one,
      members: miembros,
      distribution_strategy: Horde.UniformQuorumDistribution,
      process_redistribution: :active,
      max_restarts: 10_000,
      max_seconds: 1
    )
  end

  # El id lo genera el sistema. Devuelve {:ok, vuelo_id} o {:error, motivo}. Si no hay mayoría
  # (el quórum propio del Vuelo o el de Horde), el motivo es :no_disponible.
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

    case Horde.DynamicSupervisor.start_child(__MODULE__, {AlwaysThursday.Vuelo, datos_vuelo}) do
      {:ok, _pid_vuelo} -> {:ok, vuelo_id}
      {:error, :quorum_not_met} -> {:error, :no_disponible}
      {:error, motivo} -> {:error, motivo}
    end
  end
end
