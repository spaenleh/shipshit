## Agent skills

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root. Use the glossary's terms, and add a new concept to it before code names it.

### Coding standards

Code follows `CODING_STANDARDS.md` at the repo root. Read it before writing code. Run `cd backend && mix precommit` and, for the shell, `cargo fmt --all --check && cargo clippy --workspace --all-targets --locked -- -D warnings && cargo test --workspace --locked` before you commit.

### Where things are

- `backend/lib/shipshit/watching*`: the Ash domain (the Group, the Snapshot, Refresh).
- `backend/lib/shipshit/derivation*`: the pure rules ported from `mr_graph.py`.
- `backend/lib/shipshit/mapping*`: the pure layout and the page's facts.
- `backend/lib/shipshit/forge*`: the GitLab adapter behind the Forge behaviour.
- `backend/lib/shipshit_web/`: the LiveView, its components and the token guard.
- `crates/shipshit-shell/`: the Tauri shell.

### Issue tracker

None yet: this repo has no remote. Never add one or push without being asked.
