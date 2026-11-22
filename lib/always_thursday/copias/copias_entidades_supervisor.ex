defmodule AlwaysThursday.Copias.CopiasEntidadesSupervisor do
  @moduledoc """
  Agrupa las copias de vuelos y las de usuarios. Usa `:one_for_one`: si se cae lo de vuelos, lo de
  usuarios sigue funcionando, y al revés.
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    children = [
      {AlwaysThursday.VueloRespaldoRootSupervisor, []},
      {AlwaysThursday.Usuario.UsuarioRespaldoRootSupervisor, []}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
