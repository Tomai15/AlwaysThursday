defmodule AlwaysThursday.Usuario.UsuarioRespaldoSupervisor do
  @moduledoc """
  Supervisor de los `AlwaysThursday.Usuario.UsuarioRespaldo`. Está separado del supervisor de los
  usuarios para que un respaldo no muera con su usuario.
  """
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  # Devuelve {:ok, pid_respaldo} o {:error, motivo}.
  def start_respaldo(usuario_id, estado_usuario) do
    DynamicSupervisor.start_child(
      __MODULE__,
      {AlwaysThursday.Usuario.UsuarioRespaldo, {usuario_id, estado_usuario}}
    )
  end
end
