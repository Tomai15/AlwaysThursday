defmodule AlwaysThursday.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    topologias_cluster = Application.get_env(:libcluster, :topologies, [])
    nodos_miembros = Application.fetch_env!(:always_thursday, :miembros_cluster)

    miembros_registry_vuelos =
      Enum.map(nodos_miembros, fn nodo -> {AlwaysThursday.HordeVueloRegistry, nodo} end)

    miembros_registry_usuarios =
      Enum.map(nodos_miembros, fn nodo -> {AlwaysThursday.HordeUsuarioRegistry, nodo} end)

    # La raíz es :one_for_one: el orden solo define cómo arranca (de arriba hacia abajo) y cómo se
    # apaga (al revés).
    children = [
      # Primero libcluster, para que el nodo empiece a buscar a los demás cuanto antes (le da más
      # chances al sincronizador de ver los grupos :pg de los otros nodos).
      {Cluster.Supervisor, [topologias_cluster, [name: AlwaysThursday.ClusterSupervisor]]},
      # Inmediatamente después, para medir también la carga del arranque. Engancha su handler de
      # :telemetry en el init (ver MonitorDeCarga).
      {AlwaysThursday.Monitoreo.MonitorDeCarga, []},
      # Las tareas de lectura y escritura de copias: las usan el sincronizador (dentro de las
      # copias) y los Vuelo/Usuario, así que van antes que los dos.
      {Task.Supervisor, name: AlwaysThursday.VueloTareasSupervisor},
      {Task.Supervisor, name: AlwaysThursday.Usuario.UsuarioTareasSupervisor},
      # Las copias van antes que los procesos que respaldan: al apagar, los Vuelo y Usuario terminan
      # antes que sus copias.
      {AlwaysThursday.Copias.CopiasRootSupervisor, []},
      {Horde.Registry,
       name: AlwaysThursday.HordeVueloRegistry, keys: :unique, members: miembros_registry_vuelos},
      {AlwaysThursday.HordeVueloSupervisor, []},
      {Horde.Registry,
       name: AlwaysThursday.HordeUsuarioRegistry,
       keys: :unique,
       members: miembros_registry_usuarios},
      {AlwaysThursday.HordeUsuarioSupervisor, []},
      {AlwaysThursday.InteresVuelo.InteresVueloRootSupervisor, []},
      {AlwaysThursday.EnvioMail.EnvioMailSupervisor, []},
      # Último: cuando empieza a aceptar requests, el resto del sistema ya está levantado
      AlwaysThursdayWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: AlwaysThursday.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
