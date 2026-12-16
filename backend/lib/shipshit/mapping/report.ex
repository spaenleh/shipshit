defmodule Shipshit.Mapping.Report do
  @moduledoc """
  What the CLI is told: the snapshot of the watched Group as plain maps with stable keys, which
  `Shipshit.Socket` encodes as JSON. This is the contract an agent reads (documented in
  `skills/shipshit/SKILL.md`), so keys are added, never renamed.

  Merge Requests are `%{id: "backend!34", kind: "mr", ...}` and Base Branches
  `%{id: "backend:no-ticket/lane3-base", kind: "base", ...}`. `waits_for` and `unblocks` are
  lists of the ids of Merge Requests, sorted.
  """

  alias Shipshit.Mapping
  alias Shipshit.Watching.Snapshot

  @typedoc "A JSON-ready map."
  @type json :: %{optional(atom()) => term()}

  @doc "The whole snapshot: the Group, every Merge Request and Base Branch, and the Dependencies."
  @spec map(Snapshot.t()) :: json()
  def map(%Snapshot{} = snapshot) do
    %{
      group: group(snapshot.group),
      merge_requests: for(%{kind: :mr} = n <- snapshot.nodes, do: encode(n)),
      base_branches: for(%{kind: :base} = n <- snapshot.nodes, do: encode(n)),
      dependencies: Enum.map(snapshot.edges, &Map.take(&1, [:from, :to, :type, :quote]))
    }
  end

  @doc "What to merge first: Merge Requests that wait for nothing and hold others back, most first."
  @spec first(Snapshot.t()) :: json()
  def first(%Snapshot{} = snapshot) do
    page = Mapping.build(snapshot)

    %{
      group: group(snapshot.group),
      merge_requests:
        for n <- page.first do
          n
          |> encode()
          |> Map.put(:directly_unblocks, Enum.map(Map.get(page.succ, n.id, []), & &1.to))
        end
    }
  end

  @doc "Whose move it is: per person the Merge Requests they can act on, `person` only if given."
  @spec moves(Snapshot.t(), String.t() | nil) :: json()
  def moves(%Snapshot{} = snapshot, person) do
    page = Mapping.build(snapshot)

    people =
      for {username, list} <- page.moves, person in [nil, username] do
        %{
          username: username,
          name: page.names[username] || username,
          merge_requests: Enum.map(list, &encode/1)
        }
      end

    %{group: group(snapshot.group), people: people}
  end

  @doc """
  One Merge Request (or Base Branch) with what has to merge first, what waits for it, its
  description quotes and the same piece of work in other repositories. `nil` when `id` is unknown.
  """
  @spec show(Snapshot.t(), String.t()) :: json() | nil
  def show(%Snapshot{} = snapshot, id) do
    page = Mapping.build(snapshot)

    with %{} = n <- page.nodes[id] do
      trace = Map.get(page.traces, id, %{up: [], down: [], mates: []})
      layer = page.layout.layer
      order = fn ids -> Enum.sort_by(ids, &{Map.get(layer, &1, 0), &1}) end

      n
      |> encode()
      |> Map.merge(%{
        has_to_merge_first: Enum.map(order.(trace.up), &brief(page.nodes[&1])),
        waits_for_this: Enum.map(order.(trace.down), &brief(page.nodes[&1])),
        same_ticket: Enum.map(Map.get(page.mates, id, []), &brief/1),
        mentions: Enum.map(Map.get(n, :mentions, []), &brief(page.nodes[&1]))
      })
    end
  end

  @doc "The Group as reported: host, path and when it was last refreshed (`null` before the first)."
  @spec group(struct()) :: json()
  def group(group), do: %{host: group.host, path: group.path, refreshed_at: group.refreshed_at}

  defp brief(nil), do: nil

  defp brief(%{kind: :base} = n), do: %{id: n.id, kind: "base", title: n.title, url: n.url}

  defp brief(n),
    do: %{
      id: n.id,
      kind: "mr",
      title: n.title,
      url: n.url,
      state: n.state,
      ball: n.ball,
      move: n.move
    }

  defp encode(%{kind: :base} = n) do
    %{
      id: n.id,
      kind: "base",
      repo: n.repo,
      title: n.title,
      url: n.url,
      held: n.held,
      waits_for: n.waits_for,
      unblocks: n.unblocks
    }
  end

  defp encode(n) do
    %{
      id: n.id,
      kind: "mr",
      repo: n.repo,
      iid: n.iid,
      title: n.title,
      url: n.url,
      ticket: n.ticket,
      bot: n.bot,
      draft: n.draft,
      state: n.state,
      ball: n.ball,
      move: n.move,
      author: n.author,
      assignees: n.assignees,
      reviewers: n.reviewers,
      approved_by: n.approved_by,
      source_branch: n.source,
      target_branch: n.target,
      pipeline: n.pipeline,
      conflicts: n.conflicts,
      threads_open: n.threads_open,
      waits_for: n.waits_for,
      unblocks: n.unblocks,
      quotes: n.quotes
    }
  end
end
