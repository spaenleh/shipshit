# GitLab tokens are pasted in Settings, and the keyring is never read

Shipshit reads GitLab's REST API with a personal access token (`read_api`). Its first version trusted `glab`: it asked `glab config get token --host <host>`. That fails on a machine where `glab` keeps its token in the operating system's keyring: the command prints a stale token left in `glab`'s config file, GitLab answers 401, and the first Refresh failed with nothing to do about it.

- **Every source is tried until GitLab takes one.** The sources, in order: the token the user saved in Settings, `glab`'s config, `GITLAB_TOKEN` (when `GITLAB_HOST` names the host), a token on the host entry, and `config.toml`. A cheap request (`/user`) picks the first one GitLab doesn't refuse with a 401. When none works, the page says "no access to <host>" and links to Settings.
- **The user pastes a token in Settings**, which says how to make one on their own host, saves it, tests it ("GitLab knows you as ann, using the token saved here") and removes it. It is the first source, since it is the one the user chose.
- **The token is stored in the state directory**, in a file per host (`tokens/<host>`, mode 0600, in a directory of mode 0700), written private before it holds the secret. It is never logged, never put in an address or in what a page renders, and shown back only as its last four characters.
- **The operating system's keyring is never read**, by us or by asking `glab` for it. The user declined that, and a program that reads other programs' secrets from the keyring is one a user can't reason about.

## Considered Options

- **Read the keyring**: would make `glab`'s login work as is, at the price above.
- **Ask `glab api` to do the requests**: needs `glab` installed and logged in, and a subprocess per request, where `Forge.GitLab` makes plain HTTP calls.
- **Store the token in the database**: the database is a snapshot that can be thrown away; a secret is better in a file with its own mode.
- **OAuth**: needs an application registered on every GitLab host.

## Consequences

- A user whose `glab` is logged in through the keyring makes a token once; a user with `GITLAB_TOKEN` set needs nothing.
- The token is on disk in clear, readable by the user and root, like `glab`'s own config. An expiry date is part of the instructions, so a leaked one stops working.
