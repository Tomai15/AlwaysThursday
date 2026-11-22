import Config

# En test no se levanta el servidor HTTP: los controladores se prueban con Phoenix.ConnTest
config :always_thursday, AlwaysThursdayWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "oX2vNa2HkCu0n3RkWszAaQvOv7wyFb+kbbPndLvaj536KWkTfLhhKOmUIgcG+33o",
  server: false

config :phoenix, :plug_init_mode, :runtime

# En test no se abre una conexión SMTP. El mail queda en memoria para los asserts.
config :always_thursday, AlwaysThursday.EnvioMail.Mailer, adapter: Swoosh.Adapters.Test

config :always_thursday, :smtp_from, "test@always-thursday.local"

# Los tests corren sin nombre de nodo: el cluster es solo este nodo (quórum 1 de 1). Sin topologías de
# libcluster, así no se busca a nadie en la red.
config :always_thursday, :miembros_cluster, [:nonode@nohost]
config :libcluster, topologies: []
