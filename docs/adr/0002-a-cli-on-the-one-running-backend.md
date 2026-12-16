# A fast CLI on the one running backend

An agent that wants to know what blocks what calls `shipshit map`, `first`, `moves`, `show`, `refresh` or `watch`. The call opens the app, or reuses the instance already running, and returns at once with what the backend answered. The app outlives each call, so the human's Window and the agent's questions share one backend, one database and one snapshot: when the agent refreshes, the Window shows the new data.

That needs a single app instance and a local channel between short-lived CLI processes and it. It is akshually's design (its ADR 0002) without the blocking `review` call, since nothing here waits for the human.

- **One Rust binary, `shipshit`.** With no arguments it opens the app. With a subcommand it is a client: one connection to a Unix socket in the runtime directory per request, one JSON line out and one back (`{"v":1,"op":"first"}` and `{"v":1,"ok":{...}}`). A CLI call is fast because it starts no BEAM: it starts the backend only when none answers.
- **The backend serves the socket.** `Shipshit.Socket` calls the `Shipshit.Watching` domain's code interface and `Shipshit.Mapping.Report` shapes the answer. The socket never touches the repo. Its protocol is versioned, so a CLI and a running app of another version tell each other apart.
- **One backend per state directory.** The socket file that answers tells another backend runs; the state directory is locked too (`Shipshit.StateLock`), since two backends given different runtime directories would share the database.
- **The CLI launches the app with its Window by default**, as the shell does for a human, so the Window and the CLI share the backend. `SHIPSHIT_HEADLESS=1` starts it without a Window for servers and tests; its pages then answer 401 to everyone, since only the Window holds the launch's token.
- **Output is for reading, or JSON.** Text by default; `--json` prints the answer as it came, with keys that are added and never renamed (documented in `skills/shipshit/SKILL.md`, which `shipshit agent-help` prints). Errors go to stderr with exit status 1, and say what to do.

Agents launch Shipshit; Shipshit never launches agents, so it stays agnostic about which agent is used.

## Considered Options

- **A native CLI in Elixir**: a packaged BEAM takes about 1.5 s to start, where the Rust binary answers in milliseconds, and agents call it constantly.
- **The CLI fetches GitLab itself**: it would have the derivation rules twice, and no shared snapshot with the Window.
- **An MCP server**: ties Shipshit to agents that speak MCP. Any agent with a shell can use the CLI, and an MCP wrapper can be layered on top later.
- **HTTP on the loopback port**: the pages already use it, but every program on the machine can reach it. A Unix socket in a user-private directory is reachable only by the user.

## Consequences

- A CLI call that finds no app may take seconds the first time: the backend starts and migrates its database.
- The data is only as fresh as the last Refresh. The CLI never fetches by itself except `refresh` and `watch`.
