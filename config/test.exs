import Config

# En test no se levanta el servidor HTTP: los controladores se prueban con Phoenix.ConnTest
config :always_thursday, AlwaysThursdayWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "oX2vNa2HkCu0n3RkWszAaQvOv7wyFb+kbbPndLvaj536KWkTfLhhKOmUIgcG+33o",
  server: false

config :phoenix, :plug_init_mode, :runtime
