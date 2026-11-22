defmodule AlwaysThursday.Usuario.UsuarioRespaldo do
  @moduledoc """
  Copia del estado de un `AlwaysThursday.Usuario.Usuario` en un nodo. Funciona igual que
  `AlwaysThursday.VueloRespaldo` (versión, voto, grupo `:pg` `{:usuario, usuario_id}`, ponerse al
  día al arrancar), salvo la lápida: un usuario nunca se cierra.

  La lógica está duplicada a propósito: la replicación quedó separada por entidad.
  """

  use GenServer, restart: :transient

  alias AlwaysThursday.Usuario.UsuarioRespaldoSupervisor

  @scope_grupos AlwaysThursday.GruposDeCopias
  @supervisor_de_tareas AlwaysThursday.Usuario.UsuarioTareasSupervisor

  @tiempo_maximo_lectura_ms 5_000

  def start_link({usuario_id, estado_usuario}) do
    GenServer.start_link(__MODULE__, {usuario_id, estado_usuario})
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # Arranca una copia en cada nodo de la lista, en paralelo. Devuelve la cantidad de nodos
  # distintos donde la copia quedó creada.
  def crear_copias_en_nodos(usuario_id, estado_usuario, nodos, tiempo_maximo_ms) do
    resultados =
      Task.Supervisor.async_stream_nolink(
        @supervisor_de_tareas,
        nodos,
        fn nodo ->
          resultado_creacion =
            UsuarioRespaldoSupervisor.start_respaldo_en_nodo(nodo, usuario_id, estado_usuario)

          {nodo, resultado_creacion}
        end,
        timeout: tiempo_maximo_ms,
        on_timeout: :kill_task,
        max_concurrency: max(length(nodos), 1)
      )

    nodos_con_copia =
      Enum.flat_map(resultados, fn resultado ->
        case resultado do
          {:ok, {nodo, {:ok, _pid_copia}}} -> [nodo]
          _no_se_creo -> []
        end
      end)

    length(Enum.uniq(nodos_con_copia))
  end

  # Manda el estado completo a todas las copias del grupo, en paralelo. Devuelve la cantidad de
  # nodos distintos cuya copia contestó :guardado dentro del tiempo.
  def guardar_en_copias(usuario_id, estado_usuario, tiempo_maximo_ms) do
    copias = :pg.get_members(@scope_grupos, {:usuario, usuario_id})

    resultados =
      Task.Supervisor.async_stream_nolink(
        @supervisor_de_tareas,
        copias,
        fn pid_copia ->
          respuesta = GenServer.call(pid_copia, {:guardar, estado_usuario}, tiempo_maximo_ms)
          {node(pid_copia), respuesta}
        end,
        timeout: tiempo_maximo_ms,
        on_timeout: :kill_task,
        max_concurrency: max(length(copias), 1)
      )

    nodos_que_guardaron =
      Enum.flat_map(resultados, fn resultado ->
        case resultado do
          {:ok, {nodo, :guardado}} -> [nodo]
          _no_guardo -> []
        end
      end)

    length(Enum.uniq(nodos_que_guardaron))
  end

  # Le pide el estado a todas las copias del grupo, en paralelo. Devuelve [{nodo, estado_usuario}]
  # con las que contestaron dentro del tiempo.
  def leer_copias(usuario_id, tiempo_maximo_ms) do
    copias = :pg.get_members(@scope_grupos, {:usuario, usuario_id})

    resultados =
      Task.Supervisor.async_stream_nolink(
        @supervisor_de_tareas,
        copias,
        fn pid_copia ->
          estado_guardado = GenServer.call(pid_copia, :obtener, tiempo_maximo_ms)
          {node(pid_copia), estado_guardado}
        end,
        timeout: tiempo_maximo_ms,
        on_timeout: :kill_task,
        max_concurrency: max(length(copias), 1)
      )

    Enum.flat_map(resultados, fn resultado ->
      case resultado do
        {:ok, {nodo, estado_guardado}} -> [{nodo, estado_guardado}]
        _no_contesto -> []
      end
    end)
  end

  # true si el usuario ya tiene alguna copia en el cluster (según lo que este nodo ve en :pg).
  def tiene_copias?(usuario_id) do
    :pg.get_members(@scope_grupos, {:usuario, usuario_id}) != []
  end

  # Devuelve los usuario_id de los grupos que este nodo ve en :pg y en los que no tiene copia.
  def usuarios_sin_copia_local() do
    grupos = :pg.which_groups(@scope_grupos)

    Enum.flat_map(grupos, fn grupo ->
      case grupo do
        {:usuario, usuario_id} ->
          if :pg.get_local_members(@scope_grupos, grupo) == [] do
            [usuario_id]
          else
            []
          end

        _grupo_de_otra_entidad ->
          []
      end
    end)
  end

  # Devuelve el estado con la versión más alta de [{nodo, estado_usuario}], o nil si está vacía.
  def estado_mas_reciente(estados_por_nodo) do
    case estados_por_nodo do
      [] ->
        nil

      _hay_estados ->
        {_nodo, estado_mas_alto} =
          Enum.max_by(estados_por_nodo, fn {_nodo, estado_usuario} -> estado_usuario.version end)

        estado_mas_alto
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------------------------------------

  def init({usuario_id, estado_usuario}) do
    :ok = :pg.join(@scope_grupos, {:usuario, usuario_id}, self())
    estado_copia = %{usuario_id: usuario_id, estado_usuario: estado_usuario}
    {:ok, estado_copia, {:continue, :ponerse_al_dia}}
  end

  # Igual que en VueloRespaldo: la lectura corre en una tarea aparte para no bloquear la copia.
  def handle_continue(:ponerse_al_dia, estado_copia) do
    usuario_id = estado_copia.usuario_id

    Task.Supervisor.async_nolink(@supervisor_de_tareas, fn ->
      leer_copias(usuario_id, @tiempo_maximo_lectura_ms)
    end)

    {:noreply, estado_copia}
  end

  def handle_call({:guardar, estado_nuevo}, _from, estado_copia) do
    version_actual = estado_copia.estado_usuario.version
    version_nueva = estado_nuevo.version

    cond do
      version_nueva > version_actual ->
        {:reply, :guardado, %{estado_copia | estado_usuario: estado_nuevo}}

      version_nueva == version_actual ->
        {:reply, :guardado, estado_copia}

      true ->
        {:reply, :ignorado, estado_copia}
    end
  end

  def handle_call(:obtener, _from, estado_copia) do
    {:reply, estado_copia.estado_usuario, estado_copia}
  end

  def handle_info({referencia_tarea, estados_leidos}, estado_copia)
      when is_reference(referencia_tarea) do
    Process.demonitor(referencia_tarea, [:flush])
    estado_mas_alto = estado_mas_reciente(estados_leidos)

    cond do
      estado_mas_alto == nil ->
        {:noreply, estado_copia}

      estado_mas_alto.version <= estado_copia.estado_usuario.version ->
        {:noreply, estado_copia}

      true ->
        {:noreply, %{estado_copia | estado_usuario: estado_mas_alto}}
    end
  end

  def handle_info({:DOWN, _referencia_tarea, :process, _pid_tarea, _motivo}, estado_copia) do
    {:noreply, estado_copia}
  end
end
