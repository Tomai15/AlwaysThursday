defmodule AlwaysThursday.VueloRespaldoRootSupervisor do
  @moduledoc """
  Agrupa el supervisor de las copias de vuelos de este nodo con su sincronizador.

  Usa `:rest_for_one`: si se cae el supervisor de copias (y con él todas las copias del nodo), se
  reinicia también el sincronizador, que al arrancar vuelve a crear las copias que faltan.
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    children = [
      {AlwaysThursday.VueloRespaldoSupervisor, []},
      {AlwaysThursday.VueloSincronizador, []}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
