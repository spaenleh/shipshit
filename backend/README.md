# Shipshit backend

The Phoenix LiveView and Ash backend of Shipshit ([ADR 0001](../docs/adr/0001-phoenix-and-ash-in-a-tauri-shell.md)). It serves the Window. Read [`CODING_STANDARDS.md`](../CODING_STANDARDS.md) first.

Versions are pinned in `.tool-versions` (Erlang and Elixir; `mise install` or `asdf install`).

```sh
mix setup            # deps and assets
mix test             # tests
mix precommit        # unused deps, format check, warnings as errors, credo --strict, tests
mix phx.server       # dev server on 127.0.0.1:4000 (SHIPSHIT_PORT changes the port), no token needed
```

State lives in the state directory (`SHIPSHIT_STATE_DIR`, else `~/Library/Application Support/shipshit` on macOS, `$XDG_STATE_HOME/shipshit` elsewhere; see `Shipshit.StateDir`). Dev and test use their own directories under `tmp/` and the system temp directory.

Release:

```sh
MIX_ENV=prod mix assets.deploy && MIX_ENV=prod mix release
```

A release serves no page without the shell's token (`SHIPSHIT_TOKEN`); run it by hand with one, e.g. `SHIPSHIT_TOKEN=x SHIPSHIT_PORT=4000 _build/prod/rel/shipshit/bin/shipshit start`, and open `http://127.0.0.1:4000/?token=x`.

## GitLab access

The app reads GitLab's REST API with, in order, the first token GitLab accepts: the one saved in Settings; the token `glab config get token --host <host>` gives; `GITLAB_TOKEN` when `GITLAB_HOST` names the host (gitlab.com when unset); a `[[hosts]]` entry in `config.toml` in the state directory:

```toml
[[hosts]]
host = "git.example.com"
token = "<a personal access token with read_api>"
```

A `glab` that keeps its token in the OS keyring has none to give (the keyring is never read). Easiest: open Settings in the app, which says how to make a token and saves it for the host (`tokens/<host>` in the state directory, mode 0600). A host whose API is not at `https://<host>/api/v4` is set with `config :shipshit, :api_bases, %{"host" => "https://…/api/v4"}`.
