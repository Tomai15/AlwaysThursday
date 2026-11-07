defmodule AlwaysThursday.Usuario.UsuarioSupervisor do
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    # One for one: si un usuario se cae, se reinicia solo ese usuario
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  # El id lo genera el sistema. Devuelve {:ok, usuario_id}.
  def start_usuario(mail_usuario) do
    usuario_id = Uniq.UUID.uuid7()

    case DynamicSupervisor.start_child(
           __MODULE__,
           {AlwaysThursday.Usuario.Usuario, {usuario_id, mail_usuario}}
         ) do
      {:ok, _pid_usuario} -> {:ok, usuario_id}
      {:error, motivo} -> {:error, motivo}
    end
  end

  def get_usuarios() do
    DynamicSupervisor.which_children(__MODULE__)
  end
end
