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

**Window**:
The one app window, showing the Map of the watched Group.
