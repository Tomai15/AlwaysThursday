defmodule AlwaysThursday.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # Starts a worker by calling: AlwaysThursday.Worker.start_link(arg)
      # {AlwaysThursday.Worker, arg}
      {Registry, keys: :unique, name: AlwaysThursday.VueloRegistry},
      {AlwaysThursday.Vuelo.Supervisor, []},
      {Registry, keys: :unique, name: AlwaysThursday.UsuarioRegistry},
      {AlwaysThursday.Usuario.UsuarioSupervisor, []},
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
