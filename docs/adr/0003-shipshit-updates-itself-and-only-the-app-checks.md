# Shipshit updates itself, and only the app checks for updates

Shipshit installs into locations the user can always write to, with no sudo: `~/.local/bin` (plus the launcher entry) on Linux, and `~/Applications/Shipshit.app` with a `~/.local/bin` symlink on macOS. It replaces its own install in place, from the app's update notice or from `shipshit update`, after checking the release's `SHA256SUMS`. A one-line install script that only re-installs would barely beat downloading by hand, and an update that needs sudo couldn't run from the app. This is akshually's decision (its ADR 0003), ported.

Only the app checks for a newer release, at launch and then daily, and only it shows a notice (Update, then Restart). The CLI calls agents make never touch the network for this and never print a hint: agents parse their output, so a check there would add latency and noise for a reader who can't act on it. The check can be turned off with `check_for_updates = false` in `config.toml` in the state directory.

The releases are GitHub Releases of the repository the workspace names (`repository` in the root `Cargo.toml`, the one place it is written down; a placeholder until the repository exists). Each release has one asset per platform and a `SHA256SUMS`: `shipshit-<tag>-<target>.tar.gz` (Linux, the binary with the backend and the shell embedded) and `shipshit-<tag>-<target>.zip` (macOS, `Shipshit.app`).

## Considered Options

- **A "new version" hint on CLI calls**: reaches people who never open the app, but agents read that output, not humans.
- **Only an update check, with "re-run the install script" as the remedy**: simpler, but leaves the human to do by hand what the app can do itself.
- **Installing into `/Applications` and `/usr/local/bin`**: conventional on macOS, but needs sudo or an admin account, so self-update could fail on an install it made itself.
- **Tauri's updater plugin**: it needs its own signed manifest, and `shipshit update` must work from the CLI with no app running.

## Consequences

- An update refuses an install it can't write to (an old `/Applications` copy, a future package-manager install) and points to the install script.
- The CLI and the app speak a versioned protocol, so after an update the running app must restart before new CLI calls can reach it; the notice offers Restart. A CLI call that was waiting when the app restarts says so and is run again.
- The update path is tested against a mock release server and temp directories, never against a real release channel: no release exists yet.
