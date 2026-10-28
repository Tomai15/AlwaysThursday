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

  def stop_usuario(usuario_id) do
    DynamicSupervisor.terminate_child(__MODULE__, {AlwaysThursday.Usuario.Usuario, usuario_id})
  end

  def get_usuarios() do
    DynamicSupervisor.which_children(__MODULE__)
  end

  def get_usuario(usuario_id) do
    hijos = DynamicSupervisor.which_children(__MODULE__)

    Enum.find(hijos, fn {_id, pid, _tipo, _modulos} ->
      pid == AlwaysThursday.Usuario.Usuario.get_pid(usuario_id)
    end)
  end

  def get_usuario_pid(usuario_id) do
    hijos = DynamicSupervisor.which_children(__MODULE__)

    hijo_encontrado =
      Enum.find(hijos, fn {_id, pid, _tipo, _modulos} ->
        pid == AlwaysThursday.Usuario.Usuario.get_pid(usuario_id)
      end)

    elem(hijo_encontrado, 1)
  end
end
