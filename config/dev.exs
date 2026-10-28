import Config

config :always_thursday, AlwaysThursdayWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4000],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "s+C/fcij5rlLeeWG5Vb43nDGmPz9Ad7++NsZWRJDbIFEnvrG/dch5TLWSSblvFVD"

config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime
