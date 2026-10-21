defmodule AlwaysThursday.InteresVuelo.InteresVueloRootSupervisor do
  @moduledoc """
  Agrupa el PubSub con los procesos que se suscriben a él.

  Usa `:rest_for_one`: si se cae el PubSub, se reinician también el registry y el
  supervisor de intereses, que al volver a arrancar se suscriben de nuevo y re-escanean.
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    children = [
      {Phoenix.PubSub, name: AlwaysThursday.PubSub},
      {Registry, keys: :unique, name: AlwaysThursday.InteresVueloRegistry},
      {AlwaysThursday.InteresVuelo.InteresVueloSupervisor, []}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
