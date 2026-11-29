defmodule AlwaysThursday do
  @moduledoc """
  Fachada del sistema: es lo único que llama la capa web.

  Antes de hablarle a un vuelo, verifica en el `HordeVueloRegistry` que exista y, si no, devuelve
  `{:error, :vuelo_inexistente}` (la API responde 404). Como ese registry es eventualmente
  consistente entre nodos, reintenta la búsqueda hasta 500 ms antes de decir que no existe. Lo mismo con el usuario al reservar.
  Si el proceso termina justo entre esa verificación y el `GenServer.call`, el call hace un exit
  `{:noproc, _}` que mata al proceso del request y el cliente recibe un 500.

  En el resto de las funciones de usuario no se verifica: si no existe, 500 (let it crash).

  Cualquier función puede devolver `{:error, :no_disponible}` si el cluster no puede atender el
  pedido (sin mayoría de nodos, o el vuelo/usuario se está restaurando o cerrando).
  """

  alias AlwaysThursday.HordeUsuarioSupervisor
  alias AlwaysThursday.HordeVueloSupervisor
  alias AlwaysThursday.Usuario.Usuario

  # Cuánto se reintenta la búsqueda en el registry antes de responder "no existe" (ver
  # esta_registrado?/3).
  @espera_maxima_registry_ms 500
  @espera_entre_busquedas_ms 50

  # Los seis módulos Horde: todos tienen su propia lista de miembros.
  @modulos_horde [
    AlwaysThursday.HordeVueloRegistry,
    AlwaysThursday.HordeVueloSupervisor,
    AlwaysThursday.HordeUsuarioRegistry,
    AlwaysThursday.HordeUsuarioSupervisor,
    AlwaysThursday.HordeInteresVueloRegistry,
    AlwaysThursday.HordeInteresVueloSupervisor
  ]

  # Devuelve {:ok, usuario_id} o {:error, :no_disponible}.
  def crear_usuario(mail_usuario) do
    HordeUsuarioSupervisor.start_usuario(mail_usuario)
  end

  # Recibe los datos del vuelo sin id. Devuelve {:ok, vuelo_id} o {:error, :no_disponible}.
  def crear_vuelo(datos_vuelo) do
    HordeVueloSupervisor.start_vuelo(datos_vuelo)
  end

  # Devuelve {:ok, vuelo}, {:error, :vuelo_inexistente} o {:error, :no_disponible}. Un vuelo
  # cerrado ya no existe.
  def obtener_vuelo(vuelo_id) do
    if vuelo_existe?(vuelo_id) do
      AlwaysThursday.Vuelo.obtener_datos(vuelo_id)
    else
      {:error, :vuelo_inexistente}
    end
  end

  # Recibe lugar_origen, lugar_destino, fecha_interes y mes_interes. Devuelve
  # {:ok, interes_vuelo_id} o {:error, :no_disponible}.
  def agregar_interes(usuario_id, datos_interes) do
    datos_interes_con_usuario = Map.put(datos_interes, :usuario_id, usuario_id)
    Usuario.agregar_interes_vuelo(datos_interes_con_usuario)
  end

  # Devuelve {:ok, vuelos} (los vuelos que coincidieron con algún interés del usuario) o
  # {:error, :no_disponible}.
  def obtener_vuelos_coincidentes(usuario_id) do
    case Usuario.obtener_vuelos_coincidentes(usuario_id) do
      {:error, :no_disponible} -> {:error, :no_disponible}
      vuelos -> {:ok, vuelos}
    end
  end

  # Devuelve :ok o {:error, motivo}, con motivo :usuario_inexistente, :vuelo_inexistente,
  # :reserva_existente o :no_disponible.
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
  # :vuelo_cerrado, :sin_reserva, :compra_existente, {:sin_lugar, tipos_faltantes} o
  # :no_disponible.
  #
  # Cuando se vende el último asiento, el Vuelo cierra y su proceso termina con :normal. Las
  # compras que esperaban en su mailbox reciben un exit {:normal, _}: se responde :vuelo_cerrado
  # (la API da 409). Cualquier otro exit sigue de largo (let it crash, 500).
  def comprar_asientos(vuelo_id, usuario_id, pedido_asientos) do
    if vuelo_existe?(vuelo_id) do
      try do
        AlwaysThursday.Vuelo.comprar(vuelo_id, usuario_id, pedido_asientos)
      catch
        :exit, {:normal, _detalle_del_call} -> {:error, :vuelo_cerrado}
      end
    else
      {:error, :vuelo_inexistente}
    end
  end

  # Le pide el resumen de carga al MonitorDeCarga de cada nodo de la lista fija de miembros, de a
  # uno (cada uno espera hasta 5 s). Devuelve una lista con un {nodo, resultado} por miembro, donde
  # resultado es {:ok, resumen} o {:error, :no_disponible} si ese nodo no contestó.
  def obtener_monitoreo do
    nodos_miembros = Application.fetch_env!(:always_thursday, :miembros_cluster)

    Enum.map(nodos_miembros, fn nodo ->
      resultado = AlwaysThursday.Monitoreo.MonitorDeCarga.obtener_resumen(nodo)
      {nodo, resultado}
    end)
  end

  # Saca un nodo de la lista de miembros de los seis módulos Horde. Alcanza con llamarla en un
  # solo nodo: el cambio se propaga a los demás por el CRDT de Horde. Desde ahí, ese nodo deja de
  # contar para la mayoría. Devuelve :ok.
  def dar_de_baja_nodo(nodo) do
    Enum.each(@modulos_horde, fn modulo_horde ->
      miembros_actuales = Horde.Cluster.members(modulo_horde)

      miembros_sin_el_nodo =
        Enum.reject(miembros_actuales, fn {_nombre, nodo_miembro} -> nodo_miembro == nodo end)

      :ok = Horde.Cluster.set_members(modulo_horde, miembros_sin_el_nodo)
    end)
  end

  defp vuelo_existe?(vuelo_id) do
    esta_registrado?(AlwaysThursday.HordeVueloRegistry, vuelo_id, @espera_maxima_registry_ms)
  end

  defp usuario_existe?(usuario_id) do
    esta_registrado?(AlwaysThursday.HordeUsuarioRegistry, usuario_id, @espera_maxima_registry_ms)
  end

  # El registry de Horde es eventualmente consistente: un proceso recién creado en otro nodo puede
  # tardar un ciclo de sincronización (300 ms) en aparecer acá. Antes de responder "no existe" se
  # vuelve a buscar cada 50 ms, hasta 500 ms en total. Corre en el proceso del request.
  defp esta_registrado?(registry, clave, tiempo_restante_ms) do
    cond do
      Horde.Registry.lookup(registry, clave) != [] ->
        true

      tiempo_restante_ms <= 0 ->
        false

      true ->
        Process.sleep(@espera_entre_busquedas_ms)
        esta_registrado?(registry, clave, tiempo_restante_ms - @espera_entre_busquedas_ms)
    end
  end
end
