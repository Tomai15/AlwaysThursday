defmodule AlwaysThursday.VueloRespaldoSupervisor do
  @moduledoc """
  Supervisor de los `AlwaysThursday.VueloRespaldo`. Está separado del supervisor de los vuelos
  para que un respaldo no muera con su vuelo.
  """
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  # Devuelve {:ok, pid_respaldo} o {:error, motivo}.
  def start_respaldo(vuelo_id, estado_vuelo) do
    DynamicSupervisor.start_child(
      __MODULE__,
      {AlwaysThursday.VueloRespaldo, {vuelo_id, estado_vuelo}}
    )
  end

  # Devuelve :ok, o {:error, :not_found} si el respaldo murió entre que se lo buscó y ahora.
  def terminar_respaldo(pid_respaldo) do
    DynamicSupervisor.terminate_child(__MODULE__, pid_respaldo)
  end
end
