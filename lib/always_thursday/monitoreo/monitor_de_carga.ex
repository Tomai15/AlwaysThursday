defmodule AlwaysThursday.Monitoreo.MonitorDeCarga do
  @moduledoc """
  Monitor de carga del nodo. Hay uno por nodo, registrado con nombre local (`__MODULE__`), así
  cualquier nodo lo encuentra con `{MonitorDeCarga, nodo}`.

  ## Cómo se entera de los requests

  `Plug.Telemetry` (en el Endpoint) emite el evento `[:phoenix, :endpoint, :stop]` al terminar cada
  request, con la duración. En su `init`, el monitor engancha un handler de `:telemetry` a ese
  evento (primero lo desengancha, por si quedó de una vida anterior del monitor).

  El handler corre **en el proceso del request** y le avisa al monitor con un `call` (timeout
  default, 5 s). Si el `call` falla (monitor caído o lento), no se captura: `:telemetry` atrapa el
  error, **desengancha el handler** y lo deja en el log. Desde ahí el nodo no cuenta requests
  hasta que el monitor se reinicie y lo vuelva a enganchar.

  ## Métricas

    * requests por segundo **de la última ventana de 5 s**: los requests que llegaron entre los dos
      últimos reportes, divididos por los segundos que pasaron entre ellos. Así se ve una ráfaga
      aunque el nodo lleve mucho tiempo prendido. Al arrancar vale 0 hasta el primer reporte.
    * duración promedio de los requests, en milisegundos (acumulada desde que arrancó el monitor).
    * vuelos y usuarios que corren en este nodo (lectura local de los registries de Horde).
    * procesos totales de la VM y run queue (procesos listos esperando un scheduler).

  Cada 5 s escribe el resumen con `Logger.info`, y con `Logger.warning` si es un pico (más de 50
  requests por segundo).

  ## Estado del proceso

  `%{requests_totales: n, duracion_total_ms: n, requests_en_ventana: n, inicio_ventana_ms: n,
  requests_por_segundo: n}`. `requests_en_ventana` cuenta desde `inicio_ventana_ms` (tiempo
  monotónico, solo sirve para medir intervalos); en cada reporte se calcula `requests_por_segundo`
  y la ventana vuelve a cero.
  """
  use GenServer

  require Logger

  @intervalo_reporte_ms 5_000
  @umbral_pico_requests_por_segundo 50
  @id_handler_telemetry {__MODULE__, :fin_de_request}
  @evento_fin_de_request [:phoenix, :endpoint, :stop]

  def start_link(_argumentos) do
    GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # La llama el handler de :telemetry, en el proceso del request. Devuelve :ok.
  def registrar_request(duracion_ms) do
    GenServer.call(__MODULE__, {:registrar_request, duracion_ms})
  end

  # Le pide el resumen al monitor del nodo indicado (puede ser este mismo). Devuelve
  # {:ok, resumen} o {:error, :no_disponible} si ese monitor no contesta (nodo caído, monitor
  # caído o pasaron los 5 s del timeout).
  def obtener_resumen(nodo) do
    try do
      resumen = GenServer.call({__MODULE__, nodo}, :obtener_resumen)
      {:ok, resumen}
    catch
      :exit, _motivo -> {:error, :no_disponible}
    end
  end

  # Handler de :telemetry para el evento de fin de request. Es pública porque :telemetry la llama
  # desde afuera del módulo, pero no es para usarla directamente.
  def manejar_fin_de_request(_evento, mediciones, _metadata, _configuracion) do
    duracion_microsegundos =
      System.convert_time_unit(mediciones.duration, :native, :microsecond)

    duracion_ms = duracion_microsegundos / 1_000
    registrar_request(duracion_ms)
  end

  # ---------------------------------------------------------------------------------------------
  # Callbacks
  # ---------------------------------------------------------------------------------------------

  def init(nil) do
    enganchar_handler_telemetry()
    Process.send_after(self(), :reportar, @intervalo_reporte_ms)

    estado_proceso = %{
      requests_totales: 0,
      duracion_total_ms: 0,
      requests_en_ventana: 0,
      inicio_ventana_ms: System.monotonic_time(:millisecond),
      requests_por_segundo: 0.0
    }

    {:ok, estado_proceso}
  end

  def handle_call({:registrar_request, duracion_ms}, _from, estado_proceso) do
    estado_actualizado = %{
      estado_proceso
      | requests_totales: estado_proceso.requests_totales + 1,
        duracion_total_ms: estado_proceso.duracion_total_ms + duracion_ms,
        requests_en_ventana: estado_proceso.requests_en_ventana + 1
    }

    {:reply, :ok, estado_actualizado}
  end

  def handle_call(:obtener_resumen, _from, estado_proceso) do
    {:reply, calcular_resumen(estado_proceso), estado_proceso}
  end

  def handle_info(:reportar, estado_proceso) do
    estado_con_ventana_cerrada = cerrar_ventana(estado_proceso)
    resumen = calcular_resumen(estado_con_ventana_cerrada)
    texto_resumen = resumen_a_texto(resumen)

    if resumen.pico do
      Logger.warning("Pico de carga en #{node()}: #{texto_resumen}")
    else
      Logger.info("Carga de #{node()}: #{texto_resumen}")
    end

    Process.send_after(self(), :reportar, @intervalo_reporte_ms)
    {:noreply, estado_con_ventana_cerrada}
  end

  # ---------------------------------------------------------------------------------------------
  # Funciones internas
  # ---------------------------------------------------------------------------------------------

  # Si el handler quedó enganchado de una vida anterior del monitor, :telemetry.attach devolvería
  # {:error, :already_exists}; por eso primero se desengancha (si no estaba, devuelve
  # {:error, :not_found} y no pasa nada).
  defp enganchar_handler_telemetry do
    :telemetry.detach(@id_handler_telemetry)

    # Function.capture arma una referencia a la función pública Modulo.funcion/aridad. :telemetry
    # recomienda funciones de un módulo (no fn anónimas) para los handlers.
    funcion_handler = Function.capture(__MODULE__, :manejar_fin_de_request, 4)

    :ok =
      :telemetry.attach(
        @id_handler_telemetry,
        @evento_fin_de_request,
        funcion_handler,
        nil
      )
  end

  # Calcula los requests por segundo de la ventana que termina ahora y arranca una nueva.
  defp cerrar_ventana(estado_proceso) do
    momento_actual_ms = System.monotonic_time(:millisecond)
    milisegundos_de_ventana = momento_actual_ms - estado_proceso.inicio_ventana_ms

    # Mínimo 1 ms, para no dividir por cero.
    segundos_de_ventana = max(milisegundos_de_ventana, 1) / 1_000
    requests_por_segundo = estado_proceso.requests_en_ventana / segundos_de_ventana

    %{
      estado_proceso
      | requests_en_ventana: 0,
        inicio_ventana_ms: momento_actual_ms,
        requests_por_segundo: requests_por_segundo
    }
  end

  defp calcular_resumen(estado_proceso) do
    requests_por_segundo = estado_proceso.requests_por_segundo

    duracion_promedio_ms =
      if estado_proceso.requests_totales == 0 do
        0.0
      else
        estado_proceso.duracion_total_ms / estado_proceso.requests_totales
      end

    %{
      requests_por_segundo: Float.round(requests_por_segundo, 2),
      duracion_promedio_ms: Float.round(duracion_promedio_ms, 2),
      vuelos: contar_procesos_locales(AlwaysThursday.HordeVueloRegistry),
      usuarios: contar_procesos_locales(AlwaysThursday.HordeUsuarioRegistry),
      procesos: :erlang.system_info(:process_count),
      run_queue: :erlang.statistics(:run_queue),
      pico: requests_por_segundo > @umbral_pico_requests_por_segundo
    }
  end

  # Cuenta los procesos de ese registry de Horde que corren en este nodo. El registry es un CRDT
  # con una copia en cada nodo: la consulta es local, aunque puede estar un poco atrasada.
  defp contar_procesos_locales(registry) do
    # Match spec: cada entrada es {clave, pid, valor}; se ignoran la clave y el valor y se
    # devuelve solo el pid.
    patron = {:_, :"$1", :_}
    condiciones = []
    resultado = [:"$1"]
    pids = Horde.Registry.select(registry, [{patron, condiciones, resultado}])

    Enum.count(pids, fn pid -> node(pid) == node() end)
  end

  defp resumen_a_texto(resumen) do
    "#{resumen.requests_por_segundo} requests/s, " <>
      "#{resumen.duracion_promedio_ms} ms promedio, " <>
      "#{resumen.vuelos} vuelos, #{resumen.usuarios} usuarios, " <>
      "#{resumen.procesos} procesos, run queue #{resumen.run_queue}"
  end
end
