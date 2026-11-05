import Config

config :always_thursday, AlwaysThursdayWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [formats: [json: AlwaysThursdayWeb.ErrorJSON], layout: false]

# El id que pone Plug.RequestId aparece en cada línea de log del request
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Usamos el módulo JSON de Elixir en vez de Jason
config :phoenix, :json_library, JSON

# El envío es por SMTP. Los adapters HTTP de Swoosh no se usan, así que no hace falta cliente HTTP.
config :swoosh, :api_client, false

import_config "#{config_env()}.exs"
