# Phoenix LiveView and Ash behind a Tauri shell

Shipshit is a Phoenix LiveView app whose logic is an Ash domain on SQLite, shown in a Tauri window. It turns a Python prototype (`mr_graph.py` and its `template.html`) into an app, with the architecture of an earlier app of the same shape (Phoenix LiveView and Ash behind a Tauri shell).

The prototype fetched through `glab api`, derived everything in one script and drew it with a page script. Here the Elixir backend fetches from GitLab's REST API itself, derives the Dependencies, States and layout in pure modules, and LiveView draws positioned cards and SVG paths. The `Shipshit.Watching` domain is the one entry point: the Group, its Snapshot and the Refresh that replaces it. The derivation and the layout are ports of the prototype and are pinned against the map it drew for a real group.

The Tauri shell (`crates/shipshit-shell`) starts the backend on a free loopback port with a token of this launch only, opens the Window on it, and stops the backend when the Window closes. The backend ends when its stdin closes, so it also ends when the shell dies.

## Considered Options

- **Keep the Python script and show its page in the Window**: no group setting in the app, no history to build on, and a Python install to ship.
- **Rust with an embedded scripting UI, as that earlier app first did**: the domain's rules (whose move it is, what a Refresh replaces) are the point, and Ash declares them in one place.
- **A client-side page that fetches GitLab itself**: it would keep the token in the webview and every derivation rule in JavaScript.
- **Tailwind and daisyUI, as that earlier app does**: the page keeps the prototype's own design tokens (light and dark) in one hand-written style sheet, so there is no CSS toolchain beyond esbuild.

## Consequences

- Phoenix serves the Window over loopback HTTP, which every program on the machine can reach. A per-launch token guards the pages and the LiveView socket.
- The first version runs against a locally built `mix release` (or the dev server). The release is not embedded in the binary, there is no self-update, installer or CI; see the README.
- GitLab's login is read from `glab` when it keeps a token in its config, else `GITLAB_TOKEN`, else a token pasted into `config.toml` in the state directory. A `glab` that keeps its token only in the OS keyring can't be asked for it.
- Fetching is a snapshot, not a live view: the Window says when its data is from, and Refresh fetches again.
