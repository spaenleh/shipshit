import Config

# Executed for all environments, including releases, after compilation and before the system
# starts. The database path and the secrets depend on the state directory, which the application
# sets up when it starts (lib/shipshit/application.ex): nothing is read from SECRET_KEY_BASE or
# DATABASE_PATH.
if config_env() in [:dev, :prod] do
  # The shell passes the port it picked; 4000 is for running the backend by hand.
  port = String.to_integer(System.get_env("SHIPSHIT_PORT", "4000"))

  # An open Window's connections would otherwise keep the endpoint from stopping for 15 seconds,
  # past the shell's patience for the backend to end after the Window closes.
  config :shipshit, ShipshitWeb.Endpoint,
    http: [ip: {127, 0, 0, 1}, port: port, thousand_island_options: [shutdown_timeout: 1_000]]

  # The shell's per-launch token: only the Window, which it opens with it, may reach the pages
  # (ShipshitWeb.WindowToken). A backend started without one serves no page.
  if token = System.get_env("SHIPSHIT_TOKEN"), do: config(:shipshit, window_token: token)
end
