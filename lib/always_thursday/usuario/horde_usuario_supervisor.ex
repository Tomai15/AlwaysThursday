defmodule AlwaysThursday.HordeUsuarioSupervisor do
  @moduledoc """
  Supervisor distribuido (Horde) de los `AlwaysThursday.Usuario.Usuario`. Igual que
  `AlwaysThursday.HordeVueloSupervisor`: lista fija de miembros, `UniformQuorumDistribution`,
  `process_redistribution: :active` y presupuesto de 10 000 reinicios en 1 s.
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

  # El id lo genera el sistema. Devuelve {:ok, usuario_id} o {:error, motivo}. Sin mayoría, el
  # motivo es :no_disponible.
  def start_usuario(mail_usuario) do
    usuario_id = Uniq.UUID.uuid7()

    resultado =
      Horde.DynamicSupervisor.start_child(
        __MODULE__,
        {AlwaysThursday.Usuario.Usuario, {usuario_id, mail_usuario}}
      )

    case resultado do
      {:ok, _pid_usuario} -> {:ok, usuario_id}
      {:error, :quorum_not_met} -> {:error, :no_disponible}
      {:error, motivo} -> {:error, motivo}
    end
  end
end
