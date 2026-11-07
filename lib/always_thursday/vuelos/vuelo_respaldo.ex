defmodule AlwaysThursday.VueloRespaldo do
  @moduledoc """
  Gemelo de un `AlwaysThursday.Vuelo`: un `Agent` que guarda una copia del estado completo del
  vuelo para que sobreviva si el proceso del vuelo se cae.

  Vive bajo otro supervisor (`VueloRespaldoSupervisor`), así que no muere con su vuelo. El que lo
  maneja es el `Vuelo`: lo crea en su `init`, le manda el estado en cada cambio, lo monitorea para
  reponerlo si se cae y lo detiene al cerrar.
  """

  # :temporary: si el respaldo se cae no vuelve (volvería vacío). Lo repone su Vuelo, que tiene el
  # estado vivo, cuando recibe el :DOWN.
  use Agent, restart: :temporary

  def start_link({vuelo_id, estado_vuelo}) do
    Agent.start_link(
      fn -> estado_vuelo end,
      name: {:via, Registry, {AlwaysThursday.VueloRespaldoRegistry, vuelo_id}}
    )
  end

  # ---------------------------------------------------------------------------------------------
  # API del cliente
  # ---------------------------------------------------------------------------------------------

  # Devuelve {:ok, pid_respaldo} o :sin_respaldo. El pid lo usa el Vuelo para monitorearlo.
  def buscar(vuelo_id) do
    case Registry.lookup(AlwaysThursday.VueloRespaldoRegistry, vuelo_id) do
      [{pid_respaldo, _valor}] -> {:ok, pid_respaldo}
      [] -> :sin_respaldo
    end
  end

  def obtener_estado(vuelo_id) do
    Agent.get(
      {:via, Registry, {AlwaysThursday.VueloRespaldoRegistry, vuelo_id}},
      fn estado_guardado -> estado_guardado end
    )
  end

  # Es un cast: el Vuelo no espera. Siempre se manda el estado completo, así que si una copia no
  # llegara a guardarse, la siguiente la incluye.
  def guardar_estado(vuelo_id, estado_vuelo) do
    Agent.cast(
      {:via, Registry, {AlwaysThursday.VueloRespaldoRegistry, vuelo_id}},
      fn _estado_anterior -> estado_vuelo end
    )
  end

  # Si el respaldo ya no existe (se cayó y el Vuelo todavía no lo repuso) no hay nada que detener.
  # Se termina a través del supervisor y no con Agent.stop, que haría crashear al Vuelo justo
  # mientras cierra si el respaldo no existe.
  def detener(vuelo_id) do
    case buscar(vuelo_id) do
      {:ok, pid_respaldo} ->
        AlwaysThursday.VueloRespaldoSupervisor.terminar_respaldo(pid_respaldo)

      :sin_respaldo ->
        :ok
    end
  end
end
