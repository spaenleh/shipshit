# The backend's release travels inside the binary

Shipshit is a plain `mix release` of the backend, the Tauri shell, and the one `shipshit` binary that is the CLI and starts the rest. A user gets one file, which has to carry the other two, since a Rust binary can't find an Elixir release on a machine that has never seen one. This is akshually's solution (its ADR 0005), ported:

- **On Linux the binary embeds a payload**: a `.tar.gz` of the release (`release/`) and the shell (`shipshit-shell`), made by `packaging/payload.sh` and included with `--features embedded` (`SHIPSHIT_PAYLOAD` names it). The first run unpacks it into `backend/<hash>/` in the state directory, with the system's `tar`. The directory is named by a hash of the payload, so a rebuilt binary never runs the backend an older one unpacked, and copies of other versions are removed (unless a process still runs from them: a backend shutting down after a restart keeps its files). A directory with the hash's name is always complete: the unpack is done in a hidden directory and renamed.
- **On macOS they sit inside `Shipshit.app`**: the release in `Contents/Resources/backend`, the shell beside the binary in `Contents/MacOS`. Embedding buys nothing there, as the app is a bundle anyway.
- **A developer overrides both**: `SHIPSHIT_BACKEND` names a release directory for `shipshit app`, `SHIPSHIT_SHELL` a shell binary, and the shell's own `SHIPSHIT_RELEASE` and `--dev <backend dir>` run a release or `mix phx.server` directly.
- **The shell does not start the backend itself**: it runs `shipshit app --headless`, which becomes the backend. So the CLI, the shell and the Window all start the backend one way, and where the backend comes from is decided in one place (`backend.rs`).

## Considered Options

- **Burrito to wrap the release**: archived upstream, and we already need our own unpack step.
- **Ship the release beside the binary and have an installer put both**: two things that can fall out of step, and the CLI launched from an agent's `PATH` would not find the release.
- **Embed on macOS too**: no gain over the bundle, and the unpacked shell would then be a bare binary instead of part of the signed app.

## Consequences

- The first start after an install or an update unpacks about 100 MB (30 MB compressed) and migrates the database: the CLI waits up to a minute for it.
- The unpacked backend lives under the state directory, so the state directory must be on a disk that can run programs.
