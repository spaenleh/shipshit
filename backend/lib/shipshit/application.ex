defmodule Shipshit.Application do
  @moduledoc false

  use Application

  alias Shipshit.{InstallSecret, StateDir, StateLock}

  @impl true
  def start(_type, _args) do
    # The secret is written into the directory before storage starts, so it must exist now.
    state_dir = StateDir.ensure!(StateDir.path())

    # Before anything touches the database: a second backend on this state directory, even with
    # another runtime directory, must not migrate or write it.
    with :ok <- StateLock.acquire(state_dir) do
      start_children(state_dir)
    end
  end

  @impl true
  def stop(_state), do: StateLock.release(StateDir.path())

  defp start_children(state_dir) do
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
        socket_children() ++
        stdin_children() ++
        [
          Shipshit.Shell,
          Shipshit.Updates,
          # Runtime options for the endpoint go here, not in `init/2`, which Phoenix deprecates.
          {ShipshitWeb.Endpoint, secret_key_base: secret}
        ]

    Supervisor.start_link(children, strategy: :one_for_one, name: Shipshit.Supervisor)
  end

  # Before the endpoint: a second backend on the same socket must fail before it binds a port.
  # Tests serve their own socket on a temp path, and the app's runs only when asked to.
  defp socket_children do
    if Application.get_env(:shipshit, :serve_socket, true),
      do: [{Shipshit.Socket, runtime_dir: Shipshit.RuntimeDir.path()}],
      else: []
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
