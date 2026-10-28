import Config

# Se evalúa al arrancar la aplicación (no al compilar), así los secretos no quedan en el código
if config_env() == :prod do
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      falta la variable de entorno SECRET_KEY_BASE.
      Se puede generar con: mix phx.gen.secret
      """

  config :always_thursday, AlwaysThursdayWeb.Endpoint,
    http: [ip: {0, 0, 0, 0}, port: 4000],
    secret_key_base: secret_key_base,
    server: true
end
