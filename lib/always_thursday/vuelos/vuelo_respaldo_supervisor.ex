defmodule AlwaysThursday.VueloRespaldoSupervisor do
  @moduledoc """
  Supervisor de las copias `AlwaysThursday.VueloRespaldo` de este nodo. Hay uno en cada nodo, con
  el mismo nombre, así que se lo puede llamar desde otro nodo con `{nombre, nodo}`.
  """
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  # Crea una copia en este nodo. La usa el sincronizador. Devuelve {:ok, pid_copia}, :ignore (si el
  # estado ya está cerrado) o {:error, motivo}.
  def start_respaldo(vuelo_id, estado_vuelo) do
    DynamicSupervisor.start_child(
      __MODULE__,
      {AlwaysThursday.VueloRespaldo, {vuelo_id, estado_vuelo}}
    )
  end

  # Crea una copia en otro nodo (o en este). La usa el Vuelo al crearse. Si el nodo no responde, el
  # start_child hace exit: lo atrapa la tarea que llama (ver VueloRespaldo.crear_copias_en_nodos).
  def start_respaldo_en_nodo(nodo, vuelo_id, estado_vuelo) do
    DynamicSupervisor.start_child(
      {__MODULE__, nodo},
      {AlwaysThursday.VueloRespaldo, {vuelo_id, estado_vuelo}}
    )
  end
end
