defmodule AlwaysThursday.Usuario.UsuarioRespaldoRootSupervisor do
  @moduledoc """
  Agrupa el supervisor de las copias de usuarios de este nodo con su sincronizador, en
  `:rest_for_one`, por el mismo motivo que `AlwaysThursday.VueloRespaldoRootSupervisor`.
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    children = [
      {AlwaysThursday.Usuario.UsuarioRespaldoSupervisor, []},
      {AlwaysThursday.Usuario.UsuarioSincronizador, []}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
