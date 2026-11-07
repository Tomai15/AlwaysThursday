defmodule AlwaysThursday.Usuario.UsuarioRespaldoRootSupervisor do
  @moduledoc """
  Agrupa el Registry de los respaldos de usuarios con su supervisor, en `:rest_for_one`, por el
  mismo motivo que `AlwaysThursday.VueloRespaldoRootSupervisor`.
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    children = [
      {Registry, keys: :unique, name: AlwaysThursday.UsuarioRespaldoRegistry},
      {AlwaysThursday.Usuario.UsuarioRespaldoSupervisor, []}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
