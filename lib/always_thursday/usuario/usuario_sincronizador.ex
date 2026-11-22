defmodule AlwaysThursday.Usuario.UsuarioSincronizador do
  @moduledoc """
  Crea en este nodo las copias de usuarios que le faltan. Funciona igual que
  `AlwaysThursday.VueloSincronizador`: al arrancar, en cada `:nodeup` y otra vez 5 segundos después.
  """
  use GenServer

  alias AlwaysThursday.Usuario.UsuarioRespaldo
  alias AlwaysThursday.Usuario.UsuarioRespaldoSupervisor

  @tiempo_maximo_lectura_ms 5_000
  @segundo_pase_despues_de_nodeup_ms 5_000

  def start_link(args) do
    GenServer.start_link(__MODULE__, args, name: __MODULE__)
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------------------------------------

  def init(_args) do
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
    usuarios_faltantes = UsuarioRespaldo.usuarios_sin_copia_local()

    Enum.each(usuarios_faltantes, fn usuario_id ->
      estados_leidos = UsuarioRespaldo.leer_copias(usuario_id, @tiempo_maximo_lectura_ms)
      estado_mas_alto = UsuarioRespaldo.estado_mas_reciente(estados_leidos)

      if estado_mas_alto != nil do
        UsuarioRespaldoSupervisor.start_respaldo(usuario_id, estado_mas_alto)
      end
    end)
  end
end
