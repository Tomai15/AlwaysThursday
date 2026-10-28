defmodule AlwaysThursdayWeb.Router do
  use Phoenix.Router, helpers: false

  import Plug.Conn
  import Phoenix.Controller

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api", AlwaysThursdayWeb do
    pipe_through :api

    post "/usuarios", UsuarioController, :crear
    post "/usuarios/:usuario_id/intereses", UsuarioController, :agregar_interes

    get "/usuarios/:usuario_id/vuelos_coincidentes",
        UsuarioController,
        :obtener_vuelos_coincidentes

    post "/vuelos", VueloController, :crear
    get "/vuelos/:vuelo_id", VueloController, :obtener
  end
end
