defmodule AlwaysThursday do
  @moduledoc """
  Fachada del sistema: es lo único que llama la capa web.

  Antes de hablarle a un vuelo, verifica en el Registry que exista y, si no, devuelve
  `{:error, :vuelo_inexistente}` (la API responde 404). Lo mismo con el usuario al reservar.
  Si el proceso termina justo entre esa verificación y el `GenServer.call`, el call hace un exit
  `{:noproc, _}` que mata al proceso del request y el cliente recibe un 500.

  En el resto de las funciones de usuario no se verifica: si no existe, 500 (let it crash).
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

  # Devuelve {:ok, vuelo} o {:error, :vuelo_inexistente}. Un vuelo cerrado ya no existe.
  def obtener_vuelo(vuelo_id) do
    if vuelo_existe?(vuelo_id) do
      {:ok, AlwaysThursday.Vuelo.obtener_datos(vuelo_id)}
    else
      {:error, :vuelo_inexistente}
    end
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

  # Devuelve :ok o {:error, motivo}, con motivo :usuario_inexistente, :vuelo_inexistente o
  # :reserva_existente.
  def reservar_vuelo(vuelo_id, usuario_id) do
    if usuario_existe?(usuario_id) do
      if vuelo_existe?(vuelo_id) do
        AlwaysThursday.Vuelo.reservar(vuelo_id, usuario_id)
      else
        {:error, :vuelo_inexistente}
      end
    else
      {:error, :usuario_inexistente}
    end
  end

  # pedido_asientos: %{ventana: n, pasillo: n, centro: n, cualquiera: n}.
  # Devuelve {:ok, asientos_asignados} o {:error, motivo}, con motivo :vuelo_inexistente,
  # :sin_reserva, :compra_existente o {:sin_lugar, tipos_faltantes}.
  def comprar_asientos(vuelo_id, usuario_id, pedido_asientos) do
    if vuelo_existe?(vuelo_id) do
      AlwaysThursday.Vuelo.comprar(vuelo_id, usuario_id, pedido_asientos)
    else
      {:error, :vuelo_inexistente}
    end
  end

  defp vuelo_existe?(vuelo_id) do
    Registry.lookup(AlwaysThursday.VueloRegistry, vuelo_id) != []
  end

  defp usuario_existe?(usuario_id) do
    Registry.lookup(AlwaysThursday.UsuarioRegistry, usuario_id) != []
  end
end
