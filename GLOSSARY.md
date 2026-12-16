# Shipshit

A desktop app that draws the open merge requests of a GitLab group as a map of what has to merge before what, who is on each one, and whose move it is.

## The Group

**Group**:
The GitLab group the app watches: a host and a path (`git.example.com`, `my-team/my-project`), chosen by the user in the app. There is one at a time; choosing another forgets the snapshot of the first.
_Avoid_: Project, organisation, namespace

**Forge**:
The hosted code platform the Group lives on. Only GitLab for now.
_Avoid_: Provider, remote

**Refresh**:
Fetching the Group from the Forge and replacing the snapshot with what came back, all at once. The map shows the data as of the last Refresh and says when that was.
_Avoid_: Sync, reload, update

**Snapshot**:
Everything stored from one Refresh: the Merge Requests, Base Branches and Dependencies. Never edited; only replaced.

## The map

**Merge Request**:
An open merge request of the Group, with who wrote and reviews it and how it stands on the Forge (draft, conflicts, pipeline, open threads, approvals).
_Avoid_: MR (except in quoting a description), PR, pull request

**Base Branch**:
A target branch that no Merge Request has as its source, such as `no-ticket/lane3-base`. It combines open Merge Requests so that later work can build on them. It has no Merge Request of its own and is never merged. It waits for the Merge Requests named in its merge commits.
_Avoid_: Throwaway branch, integration branch

**Dependency**:
"B waits for A": A has to merge before B. It is a stack (B targets A's branch), a base (B targets a Base Branch), a holds (a Base Branch waits for a Merge Request it combines) or a needs (B's description says so, and the sentence is kept as its quote). A Dependency the branches prove wins over a needs for the same pair.
_Avoid_: Edge, link, blocker

**Reduction**:
Dropping the Dependencies that a longer path already implies, and cutting one side of two descriptions that wait on each other, so the map can be laid out and read.

**State**:
Where a Merge Request stands: draft, conflict, ci (pipeline failed), threads (open threads), review, approved (waiting for others) or ready. The first rule that fits decides.

**Ball**:
The people whose move it is on a Merge Request, with the move itself ("review", "resolve the conflicts", "merge"). Nobody's, while an approved Merge Request waits for others.
_Avoid_: Owner, assignee (an assignee is only the Ball when a Merge Request is ready)

**Unblocks** / **Waits for**:
Every Merge Request that waits, however indirectly, for this one; and every one this one waits for.

**Map**:
The page's main figure: columns are merge order, bands are repositories, arrows run from what merges first to what waits.

**Column**:
One step of merge order: a Merge Request sits one column right of the furthest one it waits for.

**Band**:
The strip of the Map for one repository.

**On their own**:
Merge Requests that neither wait for another nor hold one back, so they are not on the Map.

## Access and the CLI

**Token**:
The personal access token (scope `read_api`) the user saves in Settings for one host. It is kept in the state directory for that host only, never shown back in full, and tried before the other sources (`glab`'s config, `GITLAB_TOKEN`, `config.toml`). GitLab refusing one means the next is tried.
_Avoid_: Password, API key, credentials (the sources together are the credentials)

**Settings**:
The page where the user chooses the Group and saves, removes and tests the Token of each host.

**CLI**:
The `shipshit` command: with no arguments it opens the app, with a subcommand it asks the running app what the Window shows (`map`, `first`, `moves`, `show`, `refresh`, `watch`) and prints it as text or JSON.
_Avoid_: Client (the CLI is the client of the socket)

**Socket**:
The local Unix socket the backend serves the CLI (and the shell) on, speaking line-delimited JSON, one request and one reply per connection.

**Shell**:
The Tauri program that starts the backend, shows the Window, raises it when the app is launched again, and installs and restarts into an Update.

**Release** and **Update**:
A Release is a published version of shipshit on GitHub, with one asset per platform and a `SHA256SUMS`. An Update is installing a newer Release over the running install, offered by the Window's notice (Update, then Restart) or done by `shipshit update`.

**Payload**:
The backend's release and the Shell packed into the Linux binary, unpacked on first run into a directory named by their hash.

**Window**:
The one app window, showing the Map of the watched Group.
