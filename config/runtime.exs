import Config

# Se evalúa al arrancar la aplicación (no al compilar), así los secretos no quedan en el código.
# En test no se exige la casilla: ahí el mailer usa Swoosh.Adapters.Test.
if config_env() != :test do
  relay = System.get_env("SMTP_RELAY") || raise "falta la variable de entorno SMTP_RELAY"

  puerto_texto =
    System.get_env("SMTP_PORT") || raise "falta la variable de entorno SMTP_PORT"

  username =
    System.get_env("SMTP_USERNAME") || raise "falta la variable de entorno SMTP_USERNAME"

  password =
    System.get_env("SMTP_PASSWORD") || raise "falta la variable de entorno SMTP_PASSWORD"

  direccion_desde =
    System.get_env("SMTP_FROM") || raise "falta la variable de entorno SMTP_FROM"

  tls_modo =
    System.get_env("SMTP_TLS") ||
      raise "falta la variable de entorno SMTP_TLS. Tiene que ser starttls o ssl."

  puerto =
    case Integer.parse(puerto_texto) do
      {numero, ""} ->
        numero

      _otro ->
        raise "SMTP_PORT tiene que ser un número, y llegó #{puerto_texto}"
    end

  opciones_cifrado =
    case tls_modo do
      "starttls" ->
        [tls: :always, ssl: false]

      "ssl" ->
        [ssl: true]

      _otro ->
        raise "SMTP_TLS tiene que ser starttls o ssl, y llegó #{tls_modo}"
    end

  config :always_thursday, :smtp_from, direccion_desde

  config :always_thursday,
         AlwaysThursday.EnvioMail.Mailer,
         [
           adapter: Swoosh.Adapters.SMTP,
           relay: relay,
           port: puerto,
           username: username,
           password: password,
           auth: :always
         ] ++ opciones_cifrado
end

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
