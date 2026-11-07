defmodule AlwaysThursday.VueloRespaldoRootSupervisor do
  @moduledoc """
  Agrupa el Registry de los respaldos de vuelos con su supervisor.

  Usa `:rest_for_one`: si se cae el Registry, se reinicia también el supervisor y mueren todos
  los respaldos, así no quedan respaldos vivos sin nombre. Cada `Vuelo` recibe el `:DOWN` de su
  respaldo y crea uno nuevo con su estado actual.
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    children = [
      {Registry, keys: :unique, name: AlwaysThursday.VueloRespaldoRegistry},
      {AlwaysThursday.VueloRespaldoSupervisor, []}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
