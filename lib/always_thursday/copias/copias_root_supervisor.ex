defmodule AlwaysThursday.Copias.CopiasRootSupervisor do
  @moduledoc """
  Raíz de las copias de este nodo: el scope `:pg` `AlwaysThursday.GruposDeCopias` y, debajo, las
  copias de cada entidad.

  Usa `:rest_for_one`: si se cae el scope, las copias quedan fuera de sus grupos, así que se
  reinicia todo lo de abajo (copias y sincronizadores), que vuelve a unirse y a copiar.
  """
  use Supervisor

  def start_link(args) do
    Supervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    # :pg no trae child_spec de Elixir: se arma a mano. El scope es un proceso con ese nombre.
    especificacion_scope = %{
      id: AlwaysThursday.GruposDeCopias,
      start: {:pg, :start_link, [AlwaysThursday.GruposDeCopias]}
    }

    children = [
      especificacion_scope,
      {AlwaysThursday.Copias.CopiasEntidadesSupervisor, []}
    ]

    Supervisor.init(children, strategy: :rest_for_one)
  end
end
