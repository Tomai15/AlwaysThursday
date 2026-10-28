defmodule AlwaysThursday.InteresVuelo.InteresVueloSupervisor do
  use DynamicSupervisor

  def start_link(args) do
    DynamicSupervisor.start_link(__MODULE__, args, name: __MODULE__)
  end

  def init(_args) do
    # one for one: si un proceso termina, se inicia uno nuevo
    # one for all: si un proceso termina, se terminan todos los procesos
    DynamicSupervisor.init(strategy: :one_for_one)
  end

  def start_interes_vuelo(%{
        interes_vuelo_id: interes_vuelo_id,
        usuario_id: usuario_id,
        fecha_interes: fecha_interes,
        mes_interes: mes_interes,
        lugar_origen: lugar_origen,
        lugar_destino: lugar_destino
      }) do
    DynamicSupervisor.start_child(
      __MODULE__,
      {AlwaysThursday.InteresVuelo.InteresVuelo,
       %{
         interes_vuelo_id: interes_vuelo_id,
         usuario_id: usuario_id,
         fecha_interes: fecha_interes,
         mes_interes: mes_interes,
         lugar_origen: lugar_origen,
         lugar_destino: lugar_destino
       }}
    )
  end
end
