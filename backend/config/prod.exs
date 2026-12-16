import Config

# The backend is a local desktop backend: plain HTTP on loopback, so there is no `force_ssl`, no
# public host and no SSL setup. The port comes from the environment at runtime
# (config/runtime.exs).
config :shipshit, ShipshitWeb.Endpoint,
  cache_static_manifest: "priv/static/cache_manifest.json",
  # The Window reaches the backend as 127.0.0.1 (or localhost), on whatever port the shell
  # picked, so the LiveView socket accepts those hosts on any port.
  check_origin: ["//127.0.0.1", "//localhost"],
  server: true

config :logger, level: :info
