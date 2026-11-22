import Config

config :always_thursday, AlwaysThursdayWeb.Endpoint,
  http: [ip: {0, 0, 0, 0}, port: 4000],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "s+C/fcij5rlLeeWG5Vb43nDGmPz9Ad7++NsZWRJDbIFEnvrG/dch5TLWSSblvFVD"

config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime

# Lista fija de miembros del cluster (ver docs/decisiones.md, 2026-11-14 y 2026-11-22). El cluster
# corre en Docker: cada nodo es un contenedor cuyo hostname es su nombre (nodo1@nodo1, ...).
# El puerto HTTP de cada nodo sale del número final del nombre (nodo2 -> 4002).
config :always_thursday, :miembros_cluster, [
  :nodo1@nodo1,
  :nodo2@nodo2,
  :nodo3@nodo3
]

# libcluster con Gossip (multicast en la red local) y la configuración por defecto.
config :libcluster,
  topologies: [
    gossip: [strategy: Cluster.Strategy.Gossip]
  ]
