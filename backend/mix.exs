defmodule Shipshit.MixProject do
  use Mix.Project

  def project do
    [
      app: :shipshit,
      version: "0.1.0",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      releases: releases(),
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader],
      consolidate_protocols: Mix.env() != :dev
    ]
  end

  def application do
    [
      mod: {Shipshit.Application, []},
      # `:inets` and `:ssl` are the Forge adapter's HTTP client (`Shipshit.Forge.Http`).
      extra_applications: [:logger, :runtime_tools, :inets, :ssl, :public_key]
    ]
  end

  def cli do
    [preferred_envs: [precommit: :test]]
  end

  # A plain release for the Tauri shell to start: no mix at runtime, and the exqlite NIF ships
  # inside it because it is a dependency of the application.
  defp releases do
    [shipshit: [include_executables_for: [:unix]]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:sourceror, "~> 1.8", only: [:dev, :test]},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:igniter, "~> 0.6", only: [:dev, :test]},
      {:ash_phoenix, "~> 2.0"},
      {:ash_sqlite, "~> 0.3"},
      {:ash, "~> 3.0"},
      {:toml_elixir, "~> 3.3"},
      {:phoenix, "~> 1.8.16"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.13"},
      {:ecto_sqlite3, ">= 0.0.0"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_view, "~> 1.2.0"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:bandit, "~> 1.5"}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "assets.setup", "assets.build"],
      "assets.setup": ["esbuild.install --if-missing"],
      "assets.build": ["compile", "esbuild shipshit", "esbuild shipshit_css"],
      "assets.deploy": [
        "esbuild shipshit --minify",
        "esbuild shipshit_css --minify",
        "phx.digest"
      ],
      # Runs what CI would run, in the same order.
      precommit: [
        "deps.unlock --check-unused",
        "format --check-formatted",
        "compile --warnings-as-errors",
        "credo --strict",
        "test --warnings-as-errors"
      ]
    ]
  end
end
