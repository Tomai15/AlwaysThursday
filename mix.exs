defmodule AlwaysThursday.MixProject do
  use Mix.Project

  def project do
    [
      app: :always_thursday,
      version: "0.1.0",
      elixir: "~> 1.20",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      # Necesario para que Phoenix.CodeReloader recompile en dev
      listeners: [Phoenix.CodeReloader]
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {AlwaysThursday.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:phoenix_pubsub, "~> 2.1"},
      {:phoenix, "~> 1.8"},
      {:bandit, "~> 1.5"},
      {:uniq, "~> 0.6"},
      {:swoosh, "~> 1.29"},
      {:gen_smtp, "~> 1.2"},
      {:dotenvy, "~> 1.2"},
      # Versiones exactas: horde 0.10.0 es la que se verificó con nodos reales (ver docs/decisiones.md).
      {:horde, "0.10.0"},
      {:libcluster, "3.4.1"},
      # La usa directo MonitorDeCarga (handler del evento de fin de request).
      {:telemetry, "~> 1.0"}
      # {:dep_from_hexpm, "~> 0.3.0"},
      # {:dep_from_git, git: "https://github.com/elixir-lang/my_dep.git", tag: "0.1.0"}
    ]
  end
end
