# Shipshit

<img src="packaging/icons/hicolor/128x128/apps/shipshit.png" alt="Shipshit logo" width="96" align="right">

A desktop app that shows the open merge requests of a GitLab group as a dependency map: which one has to merge before which, who wrote and reviews each, and whose move it is. It turns the `mr_graph.py` prototype into an app with the architecture of akshually: a Phoenix LiveView backend whose logic is an Ash domain on SQLite, shown in a Tauri window ([ADR 0001](docs/adr/0001-phoenix-and-ash-in-a-tauri-shell.md)), and a fast CLI for agents on the same backend ([ADR 0002](docs/adr/0002-a-cli-on-the-one-running-backend.md)).

- **Merge these first**: merge requests that wait for nothing and hold others back.
- **The map**: columns are merge order, bands are repositories; hover to trace a chain, click for details (links to GitLab and ClickUp tickets), filter by person and role, toggle same-ticket links.
- **Whose move** and **On their own**.
- **Settings**: the watched group, and the GitLab token, with instructions to make one.

A Dependency is a stack (B targets A's branch), a base (B targets a throwaway base branch that waits for the merge requests named in its merge commits) or a needs (B's description says so: "Not mergeable before !33", "Needs backend !37", "Stacked on", "the backend MR" ...). See [`GLOSSARY.md`](GLOSSARY.md).

On first run the app asks for the group to watch (host and path, e.g. `gitlab.example.com` and `my-team/my-project`); **Refresh** fetches it again and the page says when its data is from.

## Install

```sh
curl -fsSL <repository>/releases/latest/download/install.sh | bash
```

where `<repository>` is the `repository` in the root [`Cargo.toml`](Cargo.toml) (a placeholder, `OWNER/shipshit`, until the repository exists). It installs without sudo, checking the asset against the release's `SHA256SUMS`: `~/.local/bin/shipshit` and a launcher entry on Linux, `~/Applications/Shipshit.app` with a `~/.local/bin/shipshit` link on macOS. Linux needs WebKitGTK 4.1 (`webkit2gtk-4.1`) for the Window. `SHIPSHIT_VERSION=v0.1.0-rc.1` installs a given tag.

**Updating.** The app looks for a newer release at launch and then daily, and offers Update then Restart in the Window; `shipshit update` does the same from a terminal. Both check `SHA256SUMS`. `check_for_updates = false` in `config.toml` in the state directory turns the check off. **None of this has been tried against a real release channel**: no release exists yet. It is tested against a mock release server and temporary directories only.

## The CLI

`shipshit` with no arguments opens the app. With a subcommand it asks the running app (starting it if none runs) and prints text, or with `--json` what the app answered:

```sh
shipshit refresh                 # fetch the group from GitLab again
shipshit first                   # what to merge first
shipshit moves --person ann      # what a person can do now
shipshit show backend!34         # why one is stuck, and what it blocks
shipshit map                     # everything
shipshit watch gitlab.com my-team/my-project
shipshit update
```

`shipshit agent-help` prints the guide for agents, which is also [`skills/shipshit/SKILL.md`](skills/shipshit/SKILL.md). `SHIPSHIT_HEADLESS=1` starts the app without a Window, `SHIPSHIT_NO_LAUNCH=1` never starts it.

## GitLab access

The app reads GitLab's REST API with a personal access token (`read_api`). Open **Settings** in the app: it links to the page on your host where the token is made, with the steps, saves what you paste for that host only (a file in the state directory only you can read), shows only its last four characters, and has a **Test access** button that says who GitLab thinks you are, or why not. Tokens are tried in this order, the next one when GitLab refuses one: the one saved in Settings, the one `glab config get token` gives, `GITLAB_TOKEN` (with `GITLAB_HOST`), a token in `config.toml`. The operating system's keyring is never read, so a `glab` that keeps its token there has none to give.

## Layout

- `backend/`: the Phoenix and Ash app ([README](backend/README.md)).
- `crates/shipshit/`: the `shipshit` binary: the CLI, the updater, and what starts the backend (unpacking the embedded one).
- `crates/shipshit-shell/`: the Tauri shell: starts the backend with a per-launch token, opens the Window on it, stops the backend when the Window closes, raises the Window, installs and restarts into an Update.
- `packaging/`, `install.sh`: release assets, the macOS bundle, the launcher entry and the install script.
- `.github/workflows/`: CI and the release build.

## Develop

Needs Erlang and Elixir (`backend/.tool-versions`) and Rust (`rust-toolchain.toml`).

```sh
(cd backend && mix setup && MIX_ENV=prod mix assets.deploy && MIX_ENV=prod mix release)
SHIPSHIT_RELEASE=$PWD/backend/_build/prod/rel/shipshit cargo run -p shipshit-shell   # the Window, on that release
cargo run -p shipshit-shell -- --dev backend                                         # the Window, on `mix phx.server`
cd backend && mix phx.server                                                         # just the backend, at http://127.0.0.1:4000
```

A single binary, as the Linux release is built (the backend and the shell embedded; `packaging/package.sh` and `packaging/smoke_test.sh` make and check the assets):

```sh
packaging/payload.sh backend/_build/prod/rel/shipshit target/release/shipshit-shell target/payload.tar.gz
SHIPSHIT_PAYLOAD=$PWD/target/payload.tar.gz cargo build --release -p shipshit --features embedded
```

## Checks

```sh
(cd backend && mix precommit)                       # add `mix test --include e2e` for the end-to-end tests
cargo fmt --all --check && cargo clippy --workspace --all-targets --locked -- -D warnings && cargo test --workspace --locked
shellcheck install.sh packaging/*.sh backend/test/release_smoke.sh && packaging/install_test.sh
(cd backend && test/release_smoke.sh)               # after MIX_ENV=prod mix release
```

CI (`.github/workflows/ci.yml`) runs these; the release workflow builds each platform and publishes with `SHA256SUMS`. **The workflows have never run**: there is no remote, so they were checked only by running their commands locally and parsing the YAML.

## Not in the first version

- Notifications, and anything but GitLab.
- The prototype's web fonts: the page uses the system's fonts.
- Signed or notarised builds: the macOS bundle is ad-hoc signed, so Gatekeeper may need the quarantine flag cleared (the install script does).
