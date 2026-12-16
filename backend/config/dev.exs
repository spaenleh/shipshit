import Config

# Dev keeps its own state directory, so it never touches the real one.
config :shipshit, state_dir: Path.expand("../tmp/dev-state", __DIR__)

# `mix phx.server` has no shell to hand it a token: open the pages in a browser. Only this config
# and the test one opt out; a release is always guarded (ShipshitWeb.WindowToken).
config :shipshit, window_guard: false

config :ash, policies: [show_policy_breakdowns?: true]

config :shipshit, Shipshit.Repo,
  stacktrace: true,
  show_sensitive_data_on_connection_error: true

config :shipshit, ShipshitWeb.Endpoint,
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  watchers: [esbuild: {Esbuild, :install_and_run, [:shipshit, ~w(--sourcemap=inline --watch)]}]

config :logger, :default_formatter, format: "[$level] $message\n"
config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  debug_heex_annotations: true,
  debug_attributes: true,
  enable_expensive_runtime_checks: true
