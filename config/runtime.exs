import Config

# Se evalúa al arrancar la aplicación (no al compilar), así los secretos no quedan en el código.
# En test no se exige la casilla: ahí el mailer usa Swoosh.Adapters.Test.
if config_env() != :test do
  # Carga el .env (si existe) como variables de entorno. Si una variable ya está definida en el
  # sistema, gana la del sistema. No se reescriben todas las del sistema porque en Windows hay
  # variables ocultas como "=C:" que System.put_env no acepta.
  variables_del_archivo = Dotenvy.source!([".env"])

  Enum.each(variables_del_archivo, fn {nombre_variable, valor_variable} ->
    if System.get_env(nombre_variable) == nil do
      System.put_env(nombre_variable, valor_variable)
    end
  end)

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

  # gen_smtp no le pasa a :ssl con qué validar el certificado del servidor, y desde OTP 26 :ssl
  # lo valida por defecto: sin estas opciones la conexión falla con :tls_failed. Se valida contra
  # los certificados raíz del sistema operativo y se controla que el certificado sea del relay.
  opciones_tls = [
    verify: :verify_peer,
    cacerts: :public_key.cacerts_get(),
    server_name_indication: String.to_charlist(relay),
    depth: 99,
    customize_hostname_check: [
      match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
    ]
  ]

  # Con STARTTLS las opciones van en tls_options. Con SSL implícito la conexión ya arranca cifrada
  # y gen_smtp usa sockopts.
  opciones_cifrado =
    case tls_modo do
      "starttls" ->
        [tls: :always, ssl: false, tls_options: opciones_tls]

      "ssl" ->
        [ssl: true, sockopts: opciones_tls]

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

# Puerto HTTP: número final del nombre del nodo + 4000 (nodo2@maquina -> 4002). Sin nombre
# (nonode@nohost) o sin número final -> 4000. Ver docs/decisiones.md (2026-11-15).
nombre_del_nodo = Atom.to_string(node())
[parte_antes_de_la_arroba | _resto] = String.split(nombre_del_nodo, "@")

puerto_http =
  case Regex.run(~r/(\d+)$/, parte_antes_de_la_arroba) do
    [_coincidencia_completa, numero_texto] -> 4000 + String.to_integer(numero_texto)
    nil -> 4000
  end

# En dev escucha en 0.0.0.0 (todas las interfaces): dentro de un contenedor, 127.0.0.1 no se ve
# desde afuera.
if config_env() == :dev do
  config :always_thursday, AlwaysThursdayWeb.Endpoint, http: [ip: {0, 0, 0, 0}, port: puerto_http]
end

if config_env() == :prod do
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      falta la variable de entorno SECRET_KEY_BASE.
      Se puede generar con: mix phx.gen.secret
      """

  config :always_thursday, AlwaysThursdayWeb.Endpoint,
    http: [ip: {0, 0, 0, 0}, port: puerto_http],
    secret_key_base: secret_key_base,
    server: true
end
