defmodule AlwaysThursday.Usuario.Usuario do
  use GenServer

  def start_link(usuario_id) do
    GenServer.start_link(__MODULE__, usuario_id,
      name: {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}}
    )
  end

  @spec init(any()) :: {:ok, %{usuario_id: any(), vuelos_coincidentes: []}}
  def init(usuario_id) do
    {:ok, %{usuario_id: usuario_id, vuelos_coincidentes: []}}
  end

  def agregar_interes_vuelo(%{
        interes_vuelo_id: interes_vuelo_id,
        usuario_id: usuario_id,
        fecha_interes: fecha_interes,
        mes_interes: mes_interes,
        lugar_origen: lugar_origen,
        lugar_destino: lugar_destino
      }) do
    GenServer.cast(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:agregar_interes_vuelo,
       %{
         interes_vuelo_id: interes_vuelo_id,
         usuario_id: usuario_id,
         fecha_interes: fecha_interes,
         mes_interes: mes_interes,
         lugar_origen: lugar_origen,
         lugar_destino: lugar_destino
       }}
    )
  end

  def eliminar_interes_vuelo(%{interes_vuelo_id: interes_vuelo_id, usuario_id: usuario_id}) do
    GenServer.cast(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:eliminar_interes_vuelo, %{interes_vuelo_id: interes_vuelo_id, usuario_id: usuario_id}}
    )
  end

  def obtener_intereses_vuelos(usuario_id) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      :obtener_intereses_vuelos
    )
  end

  # Es un call: si el usuario no existe o no responde, el interés que avisa crashea.
  def notificar_vuelo_coincidente(usuario_id, datos_vuelo) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      {:notificar_vuelo_coincidente, datos_vuelo}
    )
  end

  def obtener_vuelos_coincidentes(usuario_id) do
    GenServer.call(
      {:via, Registry, {AlwaysThursday.UsuarioRegistry, usuario_id}},
      :obtener_vuelos_coincidentes
    )
  end

  def handle_call({:notificar_vuelo_coincidente, datos_vuelo}, _from, estado) do
    {:reply, :ok, %{estado | vuelos_coincidentes: [datos_vuelo | estado.vuelos_coincidentes]}}
  end

  def handle_call(:obtener_vuelos_coincidentes, _from, estado) do
    {:reply, estado.vuelos_coincidentes, estado}
  end
end
