defmodule AlwaysThursday.InteresVuelo.InteresVueloRootSupervisor do
  @moduledoc """
  Agrupa el PubSub con el Horde de los intereses, que son los que se suscriben a él.

  Usa `:rest_for_one`: si se cae el PubSub, mueren todos los intereses del nodo (cada suscriptor
  queda con `link` al registry del PubSub, verificado), y se reinician también el registry y el
  supervisor Horde de intereses. Como ese supervisor usa `:passive`, Horde muda los intereses del
  nodo a los otros nodos sin perderlos (verificado con 3 nodos, ver `docs/distribucion-en-curso.md`).

  Presupuesto de reinicios: el de por defecto (3 en 5 s).
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    nodos_miembros = Application.fetch_env!(:always_thursday, :miembros_cluster)

    miembros_registry =
      Enum.map(nodos_miembros, fn nodo -> {AlwaysThursday.HordeInteresVueloRegistry, nodo} end)

    children = [
      {Phoenix.PubSub, name: AlwaysThursday.PubSub},
      {Horde.Registry,
       name: AlwaysThursday.HordeInteresVueloRegistry, keys: :unique, members: miembros_registry},
      {AlwaysThursday.HordeInteresVueloSupervisor, []}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
