defmodule AlwaysThursday.Usuario.UsuarioRespaldo do
  @moduledoc """
  Gemelo de un `AlwaysThursday.Usuario.Usuario`: un `Agent` que guarda una copia del estado
  completo del usuario para que sobreviva si el proceso del usuario se cae.

  Funciona igual que `AlwaysThursday.VueloRespaldo`: lo crea el `Usuario` en su `init`, recibe el
  estado en cada cambio y el `Usuario` lo repone si se cae. El `Usuario` nunca termina, así que
  nadie lo detiene.
  """

  # :temporary: si el respaldo se cae no vuelve (volvería vacío). Lo repone su Usuario.
  use Agent, restart: :temporary

  def start_link({usuario_id, estado_usuario}) do
    Agent.start_link(
      fn -> estado_usuario end,
      name: {:via, Registry, {AlwaysThursday.UsuarioRespaldoRegistry, usuario_id}}
    )
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # Devuelve {:ok, pid_respaldo} o :sin_respaldo.
  def buscar(usuario_id) do
    case Registry.lookup(AlwaysThursday.UsuarioRespaldoRegistry, usuario_id) do
      [{pid_respaldo, _valor}] -> {:ok, pid_respaldo}
      [] -> :sin_respaldo
    end
  end

  def obtener_estado(usuario_id) do
    Agent.get(
      {:via, Registry, {AlwaysThursday.UsuarioRespaldoRegistry, usuario_id}},
      fn estado_guardado -> estado_guardado end
    )
  end

  # Es un cast con el estado completo, igual que en VueloRespaldo.
  def guardar_estado(usuario_id, estado_usuario) do
    Agent.cast(
      {:via, Registry, {AlwaysThursday.UsuarioRespaldoRegistry, usuario_id}},
      fn _estado_anterior -> estado_usuario end
    )
  end
end
