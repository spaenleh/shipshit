import Config

# Tests keep their state, database included, in a throwaway directory (removed by
# test/test_helper.exs), never in the user's real state directory.
test_state_dir = Path.join(System.tmp_dir!(), "shipshit-test-#{System.pid()}")

config :shipshit,
  state_dir: test_state_dir,
  # Tests fetch the pages without a Window token; `window_token_test.exs` tests the guard.
  serve_socket: false,
  window_guard: false,
  # Never a real GitLab: the fake, which tests program (test/support/fake_forge.ex).
  forge: Shipshit.Forge.Fake,
  # No test reads the human's own `glab`, environment or config for a token.
  credential_sources: %{glab: "/nonexistent/glab", env: %{}, config: "/nonexistent/config.toml"}

config :ash, policies: [show_policy_breakdowns?: true], disable_async?: true

# The database is the real one, on its single connection, in the throwaway state directory.
# There is no SQL sandbox: tests empty the tables instead (`Shipshit.DataCase`).
config :shipshit, ShipshitWeb.Endpoint, http: [port: 4002], server: false

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime
config :phoenix_live_view, enable_expensive_runtime_checks: true
config :phoenix, sort_verified_routes_query_params: true
