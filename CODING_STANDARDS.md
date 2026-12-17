# Coding standards

How code in this repo is written. Most of these rules describe what the code already does, and new code should match it. Tooling enforces some of them (see [Enforced by tooling](#enforced-by-tooling)); reviewers check the rest. They follow the conventions of the earlier Phoenix, Ash and Tauri app this one is modelled on.

Read [`GLOSSARY.md`](GLOSSARY.md) and the ADRs in [`docs/adr/`](docs/adr/) first.

Shipshit is a Phoenix LiveView and Ash app in a Tauri shell ([ADR 0001](docs/adr/0001-phoenix-and-ash-in-a-tauri-shell.md)), with a CLI for agents ([ADR 0002](docs/adr/0002-a-cli-on-the-one-running-backend.md)). The Elixir backend in `backend/` is where the product lives. `crates/shipshit` is the `shipshit` binary (the CLI, the updater, what starts the backend) and `crates/shipshit-shell` the Window's shell.

## Product rules

- **Use the glossary's terms** in identifiers, docs, error messages and the UI: Group, Refresh, Snapshot, Merge Request, Base Branch, Dependency, State, Ball. Don't use the synonyms it lists under _Avoid_. The exceptions are quoting GitLab's own words and short local names (`mr`).
- **A new domain concept goes into `GLOSSARY.md` first**, before code names it.
- **Write prose in British English**: recognise, colour, behaviour. Names from libraries keep their own spelling.
- **Error messages are written for the person who reads them.** Start in lower case, end without a full stop, use domain terms, and say what to do when the reader can do something: ``"no credentials for git.example.com: log in with `glab auth login` …"``.
- **Comments explain why, not what.** A constraint, a GitLab or OS quirk, a workaround, a decision; point at the ADR when there is one.
- **Name magic numbers** (a module attribute in Elixir, a `const` in Rust) with a comment saying why the value.
- **Think twice before adding a dependency.** A short, tested function beats a new package.

## Elixir and Ash (`backend/`)

### Architecture

- **`Shipshit.Watching` is the single entry point.** Its code interface is what LiveView and the socket call. Neither touches the repo, Ecto or the database, and there is no second path into the state.
- **State changes only through actions** named after the glossary's verbs: `watch` a Group, `refresh` it. A Refresh replaces the Snapshot in one transaction after fetching outside it, so a failed fetch leaves the old Snapshot.
- **The rules are pure modules.** `Shipshit.Derivation` (Dependencies, Reduction, State) and `Shipshit.Mapping` (layout, summary) take data and return data, with no database, network or time. They are pinned against the real group's map.
- **GitLab details stay behind the Forge behaviour.** `Shipshit.Forge.GitLab` maps the REST API to `Shipshit.Forge.MergeRequest`; the domain never sees a GitLab shape.
- **SQLite has one writer**: the repo runs on a single connection (`Shipshit.Repo`, `Shipshit.Storage`). Don't open a second repo or pool.
- **The database path and secrets are decided at runtime** from the state directory (`Shipshit.StateDir`), never in `config/*.exs`. Secrets are never read from the environment, with two exceptions: `GITLAB_TOKEN` (with `GITLAB_HOST`, as `glab` reads them), and the per-launch Window token (`SHIPSHIT_TOKEN`) the shell hands its child. A GitLab token the user pastes lives in `tokens/<host>` in the state directory, mode 0600 in a directory of mode 0700 (`Shipshit.Forge.TokenStore`): it is never logged, never put in an address or in rendered assigns, and shown back only as its last four characters. **The OS keyring is never read.**
- **The backend serves loopback only, over plain HTTP**, in every environment. No `force_ssl`, public host or `PHX_HOST`. The release starts no Erlang distribution (`rel/env.sh.eex`); stop it by closing its stdin or with a signal.
- **The pages answer only the Window.** Without the shell's token pages and the LiveView socket answer 401 (`ShipshitWeb.WindowToken`). Only `config/test.exs` and `config/dev.exs` set `window_guard: false`.
- **The socket is a second front door to the same domain.** `Shipshit.Socket` decodes a line of JSON, calls `Shipshit.Watching`, and `Shipshit.Mapping.Report` shapes the answer. Its protocol is versioned (`Shipshit.Socket.version/0`, `proto::VERSION` in Rust): change both together, and bump it for an incompatible change. What `Report` returns is a contract with agents: add keys, never rename them, and say so in `skills/shipshit/SKILL.md`.
- **Don't block a process on the network.** A Refresh runs in `start_async`, and the page stays usable.

### Style

- **`mix format` decides layout.** Prefer plain functions and data to new abstractions; a behaviour only for a real seam (the Forge).
- **Prefer pattern matching and `with` to deep nesting**; `credo --strict` enforces depth and alias order.
- **Return `{:ok, value}` and `{:error, reason}`** for what can fail; raise only for an invariant or when the app can't start. Best-effort work logs a warning and says why it carries on.

### Documentation

- **Every module has a `@moduledoc`**, in domain terms. Document every public function with `@doc` and a `@spec`. Name code in backticks.

### Tests

ExUnit, through three seams. A test pins behaviour someone can observe.

- **The domain's code interface** (`Shipshit.Watching`), over a real throwaway database and the fake Forge (`Shipshit.Forge.Fake`, fed from JSON fixtures). This is where the rules about Refresh are pinned.
- **The pure rules**: derivation and layout, against `test/fixtures/shop_group.json` and `shop_layout.json`, the real group's map (people and titles made up) as the prototype computed it.
- **The adapter**, against a local server that answers with GitLab-shaped fixtures (`Shipshit.MockForgeServer`).
- **LiveView tests** mount the page and assert on what it shows and what a click does. They stay thin.
- **End-to-end tests** (`test/e2e`, tagged `:e2e`, run with `mix test --include e2e`) run the real `shipshit` binary against the backend: what an agent sees byte for byte, and the CLI launching the release. They build the binary and the release themselves, or use `SHIPSHIT_BIN` and `SHIPSHIT_RELEASE` when CI has built them. `backend/test/release_smoke.sh` is the same idea one level down: the built release, with no mix, as a process.

Plus the plain public function that owns the behaviour (`StateDir.resolve/2`). Don't test private functions.

- **Name a test after the behaviour it pins**, as a sentence. One behaviour per test, arrange, act, assert.
- **Use real things where they're cheap**: the real database (no SQL sandbox; `Shipshit.DataCase` empties it before each test, so those tests are not async), real temp directories. Fake only the boundaries: the Forge and HTTP. A test never touches the network, real credentials, or the user's own state directory.
- **Don't sleep to synchronise**; wait on a message or a condition.
- **A bug fix starts with a failing test.**

## Rust (the shell)

The shell holds no logic: it starts the backend, opens the Window and stops the backend. The `shipshit` binary holds none either: it is a client of the socket, the updater, and what finds and starts the backend.

- **Libraries return typed errors** (`thiserror`); the binary uses `anyhow` with `.context("can't …")` on every call the environment can break.
- **Don't panic on input, environment, disk or network.** `unwrap()` is not allowed in production code; `expect("…")` only for an invariant, worded as the invariant.
- **Document public items with `///`**, start every module with `//!`, use the narrowest visibility that works. Declare every dependency once, in `[workspace.dependencies]`.
- **The CLI's output and exit codes are a contract with agents.** Printed text, `--json` and exit statuses are pinned by `crates/shipshit/tests/cli_contract.rs` against a stand-in app on a socket; a change to either needs a test, and the skill must name every command (a test checks it).
- **Test through public interfaces**, in `tests/`, with real temp directories and a stand-in backend script; don't sleep to synchronise. Tests of the updater, the install script and the packaging use temp directories and a mock release server, and never install into a real location (`~/Applications`, `~/.local/bin`) or touch another app's state.

## Commits

- **Start the message with a [gitmoji](https://gitmoji.dev)** as the emoji itself: 🐛 a bug fix, ✨ a feature, ✅ tests, ♻️ a refactor, 📝 documentation.
- **Then one sentence that says what changes and why.**

## Enforced by tooling

In `backend/`, `mix precommit` runs, in order: `deps.unlock --check-unused`, `format --check-formatted`, `compile --warnings-as-errors`, `credo --strict`, `test --warnings-as-errors`.

In the workspace: `cargo fmt --all --check` (`rustfmt.toml`, `max_width = 120`), `cargo clippy --workspace --all-targets --locked -- -D warnings` (no `unsafe`, no `dbg!`, `todo!` or `unimplemented!`, no unreachable `pub`; `clippy::unwrap_used` at the crate roots) and `cargo test --workspace --locked`.

CI (`.github/workflows/ci.yml`) runs them, plus `shellcheck` on the scripts, `packaging/install_test.sh`, the release smoke test and the end-to-end tests. The workflows have never run on a real runner, so a change to one is checked by running its commands locally.

For the scripts: `shellcheck install.sh packaging/*.sh backend/test/release_smoke.sh`, and `packaging/install_test.sh`.
