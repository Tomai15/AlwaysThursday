defmodule AlwaysThursday.Usuario.UsuarioRespaldoSupervisor do
  @moduledoc """
  Supervisor de las copias `AlwaysThursday.Usuario.UsuarioRespaldo` de este nodo. Igual que
  `AlwaysThursday.VueloRespaldoSupervisor`: uno por nodo, con el mismo nombre en todos.
  """
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  # Crea una copia en este nodo (la usa el sincronizador).
  def start_respaldo(usuario_id, estado_usuario) do
    DynamicSupervisor.start_child(
      __MODULE__,
      {AlwaysThursday.Usuario.UsuarioRespaldo, {usuario_id, estado_usuario}}
    )
  end

  # Crea una copia en otro nodo (o en este). La usa el Usuario al crearse.
  def start_respaldo_en_nodo(nodo, usuario_id, estado_usuario) do
    DynamicSupervisor.start_child(
      {__MODULE__, nodo},
      {AlwaysThursday.Usuario.UsuarioRespaldo, {usuario_id, estado_usuario}}
    )
  end
end
