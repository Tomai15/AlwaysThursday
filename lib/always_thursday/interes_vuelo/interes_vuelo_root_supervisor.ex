defmodule AlwaysThursday.InteresVuelo.InteresVueloRootSupervisor do
  @moduledoc """
  Agrupa el PubSub con los procesos que se suscriben a él.

  Usa `:rest_for_one`: si se cae el PubSub, se reinician también el registry y el
  supervisor de intereses; si se cae el registry, se reinicia el supervisor de intereses.
  Así no quedan intereses vivos sin suscripción o sin nombre registrado.

  Al reiniciarse, el `InteresVueloSupervisor` vuelve vacío (un `DynamicSupervisor` no
  recuerda a sus hijos), por lo que los intereses existentes se pierden. La persistencia
  quedó para la etapa distribuida (ver `docs/decisiones.md`).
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
