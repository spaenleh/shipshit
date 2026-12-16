import Config

# These enable behaviours that will become the default in the next major version of Ash. See
# https://hexdocs.pm/ash/backwards-compatibility-config.html
config :ash,
  allow_forbidden_field_for_relationships_by_default: true,
  include_embedded_source_by_default?: false,
  show_keysets_for_all_actions?: false,
  default_page_type: :keyset,
  policies: [no_filter_static_forbidden_reads?: false],
  keep_read_action_loads_when_loading?: false,
  default_actions_require_atomic?: true,
  read_action_after_action_hooks_in_order?: true,
  bulk_actions_default_to_errors?: true,
  transaction_rollback_on_error?: true,
  redact_sensitive_values_in_errors?: true,
  default_string_length_count: :codepoints,
  infer_generic_action_reactors?: false,
  many_to_many_destroy_destination_on_match?: true

config :spark,
  formatter: [
    remove_parens?: true,
    "Ash.Resource": [
      section_order: [
        :resource,
        :code_interface,
        :actions,
        :policies,
        :pub_sub,
        :preparations,
        :changes,
        :validations,
        :multitenancy,
        :attributes,
        :relationships,
        :calculations,
        :aggregates,
        :identities
      ]
    ],
    "Ash.Domain": [section_order: [:resources, :policies, :authorization, :domain, :execution]]
  ]

config :shipshit,
  ecto_repos: [Shipshit.Repo],
  ash_domains: [Shipshit.Watching],
  generators: [timestamp_type: :utc_datetime],
  # Which module reads the groups of GitLab (`Shipshit.Forge`); tests point it at a fake.
  forge: Shipshit.Forge.GitLab

config :shipshit, ShipshitWeb.Endpoint,
  # Plain HTTP on loopback only, in every env; see config/prod.exs and config/runtime.exs.
  http: [ip: {127, 0, 0, 1}],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: ShipshitWeb.ErrorHTML, json: ShipshitWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Shipshit.PubSub,
  live_view: [signing_salt: "q3Vn0hXe"]

config :phoenix_live_view, root_tag_attribute: "phx-r"

# esbuild bundles the script and the style sheet (the version is required).
config :esbuild,
  version: "0.25.4",
  shipshit: [
    args: ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ],
  shipshit_css: [
    args: ~w(css/app.css --bundle --outdir=../priv/static/assets/css),
    cd: Path.expand("../assets", __DIR__)
  ]

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
