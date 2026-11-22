defmodule AlwaysThursday.VueloSincronizador do
  @moduledoc """
  Crea en este nodo las copias de vuelos que le faltan. Hay uno por nodo.

  Recorre los grupos `:pg` de vuelos al arrancar y cada vez que se conecta un nodo (`:nodeup`).
  Como `:pg` sincroniza los grupos con el nodo recién conectado de forma asíncrona, después de
  cada `:nodeup` vuelve a recorrer 5 segundos más tarde.

  Para cada grupo sin copia local lee las copias de los otros nodos y crea la suya con la versión
  más alta. Saltea los grupos donde nadie contestó y los vuelos cerrados (lápida).
  """
  use GenServer

  alias AlwaysThursday.VueloRespaldo
  alias AlwaysThursday.VueloRespaldoSupervisor

  @tiempo_maximo_lectura_ms 5_000
  @segundo_pase_despues_de_nodeup_ms 5_000

  def start_link(args) do
    GenServer.start_link(__MODULE__, args, name: __MODULE__)
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------------------------------------

  def init(_args) do
    # Desde acá el proceso recibe {:nodeup, nodo} y {:nodedown, nodo}.
    :ok = :net_kernel.monitor_nodes(true)
    {:ok, %{}, {:continue, :sincronizar}}
  end

  def handle_continue(:sincronizar, estado) do
    sincronizar()
    {:noreply, estado}
  end

  def handle_info({:nodeup, _nodo}, estado) do
    sincronizar()
    Process.send_after(self(), :sincronizar, @segundo_pase_despues_de_nodeup_ms)
    {:noreply, estado}
  end

  def handle_info({:nodedown, _nodo}, estado) do
    {:noreply, estado}
  end

  def handle_info(:sincronizar, estado) do
    sincronizar()
    {:noreply, estado}
  end

  # ---------------------------------------------------------------------------------------------
  # Sincronización
  # ---------------------------------------------------------------------------------------------

  defp sincronizar() do
    vuelos_faltantes = VueloRespaldo.vuelos_sin_copia_local()

    Enum.each(vuelos_faltantes, fn vuelo_id ->
      estados_leidos = VueloRespaldo.leer_copias(vuelo_id, @tiempo_maximo_lectura_ms)
      estado_mas_alto = VueloRespaldo.estado_mas_reciente(estados_leidos)

      cond do
        estado_mas_alto == nil ->
          :nadie_contesto

        estado_mas_alto.estado_vuelo == :cerrado ->
          :vuelo_cerrado

        true ->
          VueloRespaldoSupervisor.start_respaldo(vuelo_id, estado_mas_alto)
      end
    end)
  end
end
