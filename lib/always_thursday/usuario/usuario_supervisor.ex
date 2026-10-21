defmodule AlwaysThursday.Usuario.UsuarioSupervisor do
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(args) do
    # One for one: si un usuario se cae, se reinicia solo ese usuario
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  def start_usuario(usuario_id) do
    DynamicSupervisor.start_child(__MODULE__, {AlwaysThursday.Usuario.Usuario, usuario_id})
  end

  def stop_usuario(usuario_id) do
    DynamicSupervisor.terminate_child(__MODULE__, {AlwaysThursday.Usuario.Usuario, usuario_id})
  end

  def get_usuarios() do
    DynamicSupervisor.which_children(__MODULE__)
  end

  def get_usuario(usuario_id) do
    DynamicSupervisor.which_children(__MODULE__)
    |> Enum.find(fn {_, pid, _, _} ->
      pid == AlwaysThursday.Usuario.Usuario.get_pid(usuario_id)
    end)
  end

  def get_usuario_pid(usuario_id) do
    DynamicSupervisor.which_children(__MODULE__)
    |> Enum.find(fn {_, pid, _, _} ->
      pid == AlwaysThursday.Usuario.Usuario.get_pid(usuario_id)
    end)
    |> elem(1)
  end
end
