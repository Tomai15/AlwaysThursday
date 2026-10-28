defmodule AlwaysThursdayWeb.Endpoint do
  @moduledoc """
  Punto de entrada HTTP. Todo request pasa por estos plugs, en orden, antes de llegar al Router.
  """
  use Phoenix.Endpoint, otp_app: :always_thursday

  @session_options [
    store: :cookie,
    key: "_always_thursday_key",
    signing_salt: "oX2vNa2H",
    same_site: "Lax"
  ]

  # Recompila el código modificado en cada request (solo en dev, ver config/dev.exs)
  if code_reloading? do
    plug Phoenix.CodeReloader
  end

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug AlwaysThursdayWeb.Router
end
