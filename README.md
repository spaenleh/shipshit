# Shipshit

A desktop app that shows the open merge requests of a GitLab group as a dependency map: which one has to merge before which, who wrote and reviews each, and whose move it is. It turns the `mr_graph.py` prototype into an app with the architecture of akshually: a Phoenix LiveView backend whose logic is an Ash domain on SQLite, shown in a Tauri window ([ADR 0001](docs/adr/0001-phoenix-and-ash-in-a-tauri-shell.md)).

- **Merge these first**: merge requests that wait for nothing and hold others back.
- **The map**: columns are merge order, bands are repositories; hover to trace a chain, click for details (links to GitLab and ClickUp tickets), filter by person and role, toggle same-ticket links.
- **Whose move** and **On their own**.

A Dependency is a stack (B targets A's branch), a base (B targets a throwaway base branch that waits for the merge requests named in its merge commits) or a needs (B's description says so: "Not mergeable before !33", "Needs backend !37", "Stacked on", "the backend MR" …). See [`GLOSSARY.md`](GLOSSARY.md).

On first run the app asks for the group to watch (host and path, e.g. `gitlab.example.com` and `my-team/my-project`); **Refresh** fetches it again and the page says when its data is from.

## Layout

- `backend/`: the Phoenix and Ash app ([README](backend/README.md)).
- `crates/shipshit-shell/`: the Tauri shell: starts the backend with a per-launch token, opens the Window on it, stops the backend when the Window closes.

## Run it

Needs Erlang and Elixir (`backend/.tool-versions`) and Rust (`rust-toolchain.toml`). GitLab access: see [backend/README.md](backend/README.md#gitlab-access).

Against a locally built release:

```sh
(cd backend && mix setup && MIX_ENV=prod mix assets.deploy && MIX_ENV=prod mix release)
SHIPSHIT_RELEASE=$PWD/backend/_build/prod/rel/shipshit cargo run -p shipshit-shell
```

Dev mode (the shell runs `mix phx.server` in the backend directory, compiling first, so it waits up to two minutes):

```sh
cargo run -p shipshit-shell -- --dev backend
```

Or just the backend, in a browser: `cd backend && mix phx.server`, then open `http://127.0.0.1:4000`.

## Checks

```sh
(cd backend && mix precommit)
cargo fmt --all --check && cargo clippy --workspace --all-targets --locked -- -D warnings && cargo test --workspace --locked
```

## Not in the first version

- Embedding and unpacking the release in the shell's binary: the shell runs a release you built.
- Self-update.
- An agents' CLI and socket.
- Installers and packaging.
- CI workflows.
- Notifications, and anything but GitLab.
- The prototype's web fonts: the page uses the system's fonts.
