defmodule AlwaysThursday.HordeInteresVueloSupervisor do
  @moduledoc """
  Supervisor distribuido (Horde) de los `AlwaysThursday.InteresVuelo.InteresVuelo`. Los intereses
  no tienen copias: si se cae su nodo, Horde los relanza en otro con sus argumentos originales.

  Usa `process_redistribution: :passive` (a diferencia de vuelos y usuarios): se verificó que, si
  este supervisor se reinicia en un nodo vivo (por ejemplo, porque se cayó el PubSub), con
  `:active` a veces se pierden intereses para siempre y con `:passive` se mudan a otros nodos sin
  perderse. Presupuesto de reinicios: el de por defecto.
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
      process_redistribution: :passive
    )
  end

  def start_interes_vuelo(%{
        interes_vuelo_id: interes_vuelo_id,
        usuario_id: usuario_id,
        fecha_interes: fecha_interes,
        mes_interes: mes_interes,
        lugar_origen: lugar_origen,
        lugar_destino: lugar_destino
      }) do
    Horde.DynamicSupervisor.start_child(
      __MODULE__,
      {AlwaysThursday.InteresVuelo.InteresVuelo,
       %{
         interes_vuelo_id: interes_vuelo_id,
         usuario_id: usuario_id,
         fecha_interes: fecha_interes,
         mes_interes: mes_interes,
         lugar_origen: lugar_origen,
         lugar_destino: lugar_destino
       }}
    )
  end

  # Devuelve :ok, o {:error, :not_found} si el interés ya no existe.
  def terminar_interes_vuelo(pid_interes) do
    Horde.DynamicSupervisor.terminate_child(__MODULE__, pid_interes)
  end
end
