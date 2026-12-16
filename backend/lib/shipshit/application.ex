defmodule Shipshit.Application do
  @moduledoc false

  use Application

  alias Shipshit.{InstallSecret, StateDir}

  @impl true
  def start(_type, _args) do
    # The secret is written into the directory before storage starts, so it must exist now.
    state_dir = StateDir.ensure!(StateDir.path())
    secret = InstallSecret.fetch!(state_dir)

    # Ash reads this when it signs keyset cursors; it is derived from the install's secret at
    # start, so it is neither in the source nor in the environment.
    Application.put_env(
      :ash,
      :keyset_signing_secret,
      InstallSecret.derive(secret, "ash keyset signing")
    )

    children =
      [
        ShipshitWeb.Telemetry,
        {Phoenix.PubSub, name: Shipshit.PubSub},
        # Migrates the database before the endpoint, which comes after it, serves anything.
        {Shipshit.Storage, state_dir: state_dir}
      ] ++
        stdin_children() ++
        [
          # Runtime options for the endpoint go here, not in `init/2`, which Phoenix deprecates.
          {ShipshitWeb.Endpoint, secret_key_base: secret}
        ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Shipshit.Supervisor)
  end

  # The shell's stdin pipe ends the backend with it (see `Shipshit.StdinWatch`).
  defp stdin_children do
    if Shipshit.StdinWatch.enabled?(), do: [Shipshit.StdinWatch], else: []
  end

  @impl true
  def config_change(changed, _new, removed) do
    ShipshitWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
