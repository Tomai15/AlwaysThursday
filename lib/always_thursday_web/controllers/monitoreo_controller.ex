defmodule AlwaysThursdayWeb.MonitoreoController do
  @moduledoc """
  Endpoint de monitoreo:

    * `GET /api/monitoreo` devuelve el resumen de carga de cada nodo de la lista fija de miembros.
      Responde siempre 200; un nodo que no contestó aparece con `"estado": "no_disponible"`.
  """
  use Phoenix.Controller, formats: [:json]

  # GET /api/monitoreo
  def obtener(conn, _parametros) do
    resultados_por_nodo = AlwaysThursday.obtener_monitoreo()

    nodos_json =
      Enum.map(resultados_por_nodo, fn {nodo, resultado} ->
        nodo_texto = Atom.to_string(nodo)

        case resultado do
          {:ok, resumen} ->
            Map.put(resumen, :nodo, nodo_texto)

          {:error, :no_disponible} ->
            %{nodo: nodo_texto, estado: "no_disponible"}
        end
      end)

    json(conn, %{nodos: nodos_json})
  end
end
