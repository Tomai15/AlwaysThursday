defmodule AlwaysThursday do
  @moduledoc """
  Fachada del sistema: es lo único que llama la capa web.

  Si un usuario o vuelo no existe, el `GenServer.call` hace un exit `{:noproc, _}` que mata al
  proceso del request y el cliente recibe un 500 (decidido: let it crash).
  """

  alias AlwaysThursday.Usuario.Usuario
  alias AlwaysThursday.Usuario.UsuarioSupervisor

  # Devuelve {:ok, usuario_id}.
  def crear_usuario(mail_usuario) do
    UsuarioSupervisor.start_usuario(mail_usuario)
  end

  # Recibe los datos del vuelo sin id. Devuelve {:ok, vuelo_id}.
  def crear_vuelo(datos_vuelo) do
    AlwaysThursday.Vuelo.Supervisor.start_vuelo(datos_vuelo)
  end

  # Devuelve el mapa con los datos del vuelo.
  def obtener_vuelo(vuelo_id) do
    AlwaysThursday.Vuelo.obtener_datos(vuelo_id)
  end

  # Recibe lugar_origen, lugar_destino, fecha_interes y mes_interes. Devuelve {:ok, interes_vuelo_id}.
  def agregar_interes(usuario_id, datos_interes) do
    datos_interes_con_usuario = Map.put(datos_interes, :usuario_id, usuario_id)
    Usuario.agregar_interes_vuelo(datos_interes_con_usuario)
  end

  # Devuelve la lista de vuelos (mapas) que coincidieron con algún interés del usuario.
  def obtener_vuelos_coincidentes(usuario_id) do
    Usuario.obtener_vuelos_coincidentes(usuario_id)
  end
end
