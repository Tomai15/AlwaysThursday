defmodule AlwaysThursday.VueloRespaldo do
  @moduledoc """
  Copia del estado de un `AlwaysThursday.Vuelo` en un nodo. Hay una por vuelo en cada nodo del
  cluster, y todas las copias de un vuelo forman el grupo `:pg` `{:vuelo, vuelo_id}` del scope
  `AlwaysThursday.GruposDeCopias`.

  - Guarda un estado solo si su versión es mayor que la que tiene (fencing de un `Vuelo` viejo) y
    contesta `:guardado` o `:ignorado`: esa respuesta es su voto en el quórum de la escritura.
  - Al arrancar (o al reiniciarla su supervisor) se une al grupo y se pone al día con la versión
    más alta de las otras copias, sin bloquearse mientras tanto.
  - Si recibe el estado cerrado del vuelo (la lápida), termina sola con `:normal`.

  Las funciones de API que hablan con todas las copias (`guardar_en_copias/3`, `leer_copias/2`,
  `detener_copias/2`, `crear_copias_en_nodos/4`) corren en el proceso que las llama, en paralelo
  con `Task.Supervisor.async_stream_nolink`: una copia lenta o muerta vuelve como `{:exit, _}` y
  cuenta como "no contestó", sin hacer crashear a quien llama.
  """

  # :transient: si termina con :normal (lápida o detención) no vuelve; si crashea, su supervisor
  # la levanta con los argumentos originales y se pone al día con las otras copias.
  use GenServer, restart: :transient

  alias AlwaysThursday.VueloRespaldoSupervisor

  @scope_grupos AlwaysThursday.GruposDeCopias
  @supervisor_de_tareas AlwaysThursday.VueloTareasSupervisor

  # Tiempo para leer las otras copias al ponerse al día (el mismo que la restauración).
  @tiempo_maximo_lectura_ms 5_000

  def start_link({vuelo_id, estado_vuelo}) do
    GenServer.start_link(__MODULE__, {vuelo_id, estado_vuelo})
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # Arranca una copia en cada nodo de la lista, en paralelo. Devuelve la cantidad de nodos
  # distintos donde la copia quedó creada (cada uno es un voto de la primera escritura).
  def crear_copias_en_nodos(vuelo_id, estado_vuelo, nodos, tiempo_maximo_ms) do
    resultados =
      Task.Supervisor.async_stream_nolink(
        @supervisor_de_tareas,
        nodos,
        fn nodo ->
          resultado_creacion =
            VueloRespaldoSupervisor.start_respaldo_en_nodo(nodo, vuelo_id, estado_vuelo)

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
  def guardar_en_copias(vuelo_id, estado_vuelo, tiempo_maximo_ms) do
    copias = :pg.get_members(@scope_grupos, {:vuelo, vuelo_id})

    resultados =
      Task.Supervisor.async_stream_nolink(
        @supervisor_de_tareas,
        copias,
        fn pid_copia ->
          respuesta = GenServer.call(pid_copia, {:guardar, estado_vuelo}, tiempo_maximo_ms)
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

  # Le pide el estado a todas las copias del grupo, en paralelo. Devuelve una lista
  # [{nodo, estado_vuelo}] con las que contestaron dentro del tiempo.
  def leer_copias(vuelo_id, tiempo_maximo_ms) do
    copias = :pg.get_members(@scope_grupos, {:vuelo, vuelo_id})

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

  # Detiene todas las copias que siguen en el grupo (las que no recibieron la lápida). Una copia
  # que ya no existe o no contesta se ignora.
  def detener_copias(vuelo_id, tiempo_maximo_ms) do
    copias = :pg.get_members(@scope_grupos, {:vuelo, vuelo_id})

    resultados =
      Task.Supervisor.async_stream_nolink(
        @supervisor_de_tareas,
        copias,
        fn pid_copia -> GenServer.stop(pid_copia, :normal, tiempo_maximo_ms) end,
        timeout: tiempo_maximo_ms,
        on_timeout: :kill_task,
        max_concurrency: max(length(copias), 1)
      )

    # async_stream es perezoso: recorrerlo es lo que hace correr las tareas.
    Enum.each(resultados, fn _resultado -> :ok end)
  end

  # true si el vuelo ya tiene alguna copia en el cluster (según lo que este nodo ve en :pg).
  # El Vuelo lo usa en su init para saber si es nuevo o si Horde lo está relanzando.
  def tiene_copias?(vuelo_id) do
    :pg.get_members(@scope_grupos, {:vuelo, vuelo_id}) != []
  end

  # Devuelve los vuelo_id de los grupos que este nodo ve en :pg y en los que no tiene copia.
  # Lo usa el sincronizador.
  def vuelos_sin_copia_local() do
    grupos = :pg.which_groups(@scope_grupos)

    Enum.flat_map(grupos, fn grupo ->
      case grupo do
        {:vuelo, vuelo_id} ->
          if :pg.get_local_members(@scope_grupos, grupo) == [] do
            [vuelo_id]
          else
            []
          end

        _grupo_de_otra_entidad ->
          []
      end
    end)
  end

  # Devuelve el estado con la versión más alta de una lista [{nodo, estado_vuelo}], o nil si la
  # lista está vacía. Las versiones son tuplas {época, nodo, contador}: Erlang compara tuplas
  # elemento por elemento, que es justo el orden decidido.
  def estado_mas_reciente(estados_por_nodo) do
    case estados_por_nodo do
      [] ->
        nil

      _hay_estados ->
        {_nodo, estado_mas_alto} =
          Enum.max_by(estados_por_nodo, fn {_nodo, estado_vuelo} -> estado_vuelo.version end)

        estado_mas_alto
    end
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------------------------------------

  def init({vuelo_id, estado_vuelo}) do
    if estado_vuelo.estado_vuelo == :cerrado do
      # Un vuelo cerrado no necesita copias: no arranca.
      :ignore
    else
      :ok = :pg.join(@scope_grupos, {:vuelo, vuelo_id}, self())
      estado_copia = %{vuelo_id: vuelo_id, estado_vuelo: estado_vuelo}
      {:ok, estado_copia, {:continue, :ponerse_al_dia}}
    end
  end

  # La lectura corre en una tarea aparte para que la copia siga contestando mientras tanto (si no,
  # dos copias que se leen al mismo tiempo se esperarían una a la otra hasta el timeout).
  def handle_continue(:ponerse_al_dia, estado_copia) do
    vuelo_id = estado_copia.vuelo_id

    Task.Supervisor.async_nolink(@supervisor_de_tareas, fn ->
      leer_copias(vuelo_id, @tiempo_maximo_lectura_ms)
    end)

    {:noreply, estado_copia}
  end

  def handle_call({:guardar, estado_nuevo}, _from, estado_copia) do
    version_actual = estado_copia.estado_vuelo.version
    version_nueva = estado_nuevo.version

    cond do
      version_nueva > version_actual ->
        estado_copia_actualizado = %{estado_copia | estado_vuelo: estado_nuevo}

        if estado_nuevo.estado_vuelo == :cerrado do
          # Lápida: contesta que la guardó y termina.
          {:stop, :normal, :guardado, estado_copia_actualizado}
        else
          {:reply, :guardado, estado_copia_actualizado}
        end

      version_nueva == version_actual ->
        # Ya la tenía (por ejemplo, la copió al ponerse al día): cuenta como guardada.
        {:reply, :guardado, estado_copia}

      true ->
        # Versión vieja: viene de un Vuelo que ya no es el dueño.
        {:reply, :ignorado, estado_copia}
    end
  end

  def handle_call(:obtener, _from, estado_copia) do
    {:reply, estado_copia.estado_vuelo, estado_copia}
  end

  # Respuesta de la tarea de ponerse al día: [{nodo, estado_vuelo}] de las copias que contestaron.
  def handle_info({referencia_tarea, estados_leidos}, estado_copia)
      when is_reference(referencia_tarea) do
    # La tarea ya terminó bien: se descarta el :DOWN que va a llegar de su monitor.
    Process.demonitor(referencia_tarea, [:flush])
    estado_mas_alto = estado_mas_reciente(estados_leidos)

    cond do
      estado_mas_alto == nil ->
        {:noreply, estado_copia}

      estado_mas_alto.version <= estado_copia.estado_vuelo.version ->
        {:noreply, estado_copia}

      estado_mas_alto.estado_vuelo == :cerrado ->
        {:stop, :normal, estado_copia}

      true ->
        {:noreply, %{estado_copia | estado_vuelo: estado_mas_alto}}
    end
  end

  # La tarea de ponerse al día falló: la copia se queda con lo que tenía; la próxima escritura del
  # Vuelo la pone al día.
  def handle_info({:DOWN, _referencia_tarea, :process, _pid_tarea, _motivo}, estado_copia) do
    {:noreply, estado_copia}
  end
end
