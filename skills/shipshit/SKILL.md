---
name: shipshit
description: Find out what blocks what among the open merge requests of a GitLab group, who has to act on each, and what to merge first, with the `shipshit` CLI. Use when asked which merge request is blocking others, what to merge next, whose move it is on a merge request, why one is stuck, or to use shipshit.
---

# shipshit

Shipshit is a desktop app that draws the open merge requests of one GitLab group as a dependency map. The `shipshit` CLI asks the running app the same questions the map answers. It opens the app, or reuses the one already running (set `SHIPSHIT_HEADLESS=1` to start it without a Window, `SHIPSHIT_NO_LAUNCH=1` to never start it), and every call returns at once.

The data is **as of the last refresh**: the answers say when that was. Run `shipshit refresh` first when freshness matters; it fetches the group from GitLab again (a few seconds to half a minute).

## What "waits for" means

B **waits for** A (A has to merge before B) when B targets A's branch (a stack), when B targets a throwaway **base branch** that holds A (a base branch combines open merge requests and is never merged), or when B's description says so ("Not mergeable before !33", "Needs backend !37", "Stacked on", "the backend MR"). A merge request's **state** is `draft`, `conflict`, `ci` (pipeline failed), `threads` (open threads), `review`, `approved` (approved, but waiting for others) or `ready`; the first rule that fits decides. Its **move** says what to do and the **ball** who has to do it (usernames; empty while an approved one waits for others).

## Commands

Ids are `<repo>!<number>`, such as `backend!34`; a base branch is `<repo>:<branch>`. Every command takes `--json` to print what the app answered, whose keys are stable (see below). Without it the output is text for reading. Errors go to stderr, nothing to stdout, exit status 1.

- `shipshit first`: the merge requests to **merge first**: those that wait for nothing and hold others back, most first. Each says its state, whose move it is, how many it holds back and which directly.
- `shipshit moves [--person <username>]`: **whose move** it is: per person, what they can do now, the ones that free the most others first. With `--person`, only that person (empty, not an error, when they have no move).
- `shipshit show <id>`: one merge request: state, move, author, reviewers, approvals, branches, pipeline, ticket; what **has to merge first**, what **waits for it**, the same ticket in other repositories, and the **sentences of its description** that declare a wait.
- `shipshit map`: the whole snapshot: every merge request by repository, the base branches, and every dependency (`from -> to (type)`, type is `stack`, `base`, `holds` or `needs`).
- `shipshit refresh`: fetch the group again; prints the group and when the data is from.
- `shipshit watch <host> <group> [--no-refresh]`: choose the group to watch (`shipshit watch gitlab.com my-team/my-project`) and fetch it. Replaces the earlier group and its snapshot.
- `shipshit update`: update shipshit itself to the newest release, in place; a human's command, not part of answering questions.
- `shipshit app [--headless]`, `shipshit` alone: open the app.
- `shipshit agent-help`: print this guide.

## Typical questions

- "What should I merge next?" `shipshit refresh`, then `shipshit first`. The top entry unblocks the most; if its state is not `ready`, its move says what has to happen (resolve conflicts, fix the pipeline, review).
- "Why is `frontend!34` stuck?" `shipshit show frontend!34`: **Has to merge first** lists what it waits for, with each one's state and move; the first not `ready` or merged is the blocker.
- "What can ann do now?" `shipshit moves --person ann`.

## JSON

The answer is an object; keys are added, never renamed. A merge request is `id`, `kind` (`"mr"`), `repo`, `iid`, `title`, `url`, `ticket` (ClickUp id or null), `bot`, `draft`, `state`, `ball` (usernames), `move`, `author` / `assignees` / `reviewers` / `approved_by` (`{username, name}`), `source_branch`, `target_branch`, `pipeline`, `conflicts`, `threads_open`, `waits_for` and `unblocks` (ids of merge requests, sorted, everything indirectly too) and `quotes` (the description sentences that declare a wait). A base branch is `id`, `kind` (`"base"`), `repo`, `title`, `url`, `held` (merge request numbers), `waits_for`, `unblocks`.

- `first`: `{group, merge_requests: [... + directly_unblocks]}`
- `moves`: `{group, people: [{username, name, merge_requests}]}`
- `show`: a merge request or base branch, plus `has_to_merge_first`, `waits_for_this`, `same_ticket` and `mentions` (each `{id, kind, title, url, state, ball, move}`).
- `map`: `{group, merge_requests, base_branches, dependencies: [{from, to, type, quote}]}`
- `refresh`, `watch`: the group, `{host, path, refreshed_at}` (`refreshed_at` is null before the first refresh).

## Errors

On stderr, worded for you. Common ones: no group is watched yet (run `shipshit watch`), GitLab refused the token or there is none (the human saves a personal access token in the app's Settings; you can't), no merge request with that id in the last refresh, and the app restarting while you waited (run the command again).
