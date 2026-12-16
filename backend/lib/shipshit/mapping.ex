defmodule Shipshit.Mapping do
  @moduledoc """
  The page's facts, from a `Shipshit.Watching.Snapshot`: the table of what to merge first, the
  laid-out map, whose move it is, the Merge Requests on their own, the people to filter by and
  what to light up when a card is traced.

  Pure: the LiveView renders this and applies the person filter to it.
  """

  alias Shipshit.Derivation.Graph
  alias Shipshit.Mapping.Layout
  alias Shipshit.Watching.Snapshot

  @type t :: %{
          nodes: %{String.t() => map()},
          merge_requests: [map()],
          layout: Layout.t(),
          first: [map()],
          moves: [{String.t(), [map()]}],
          names: %{String.t() => String.t()},
          alone: %{mine: [map()], bots: [map()]},
          people: [String.t()],
          traces: %{String.t() => %{up: [String.t()], down: [String.t()], mates: [String.t()]}},
          pred: %{String.t() => [map()]},
          succ: %{String.t() => [map()]},
          mates: %{String.t() => [map()]}
        }

  @doc "Builds the page's facts."
  @spec build(Snapshot.t()) :: t()
  def build(%Snapshot{nodes: nodes, edges: edges}) do
    layout = Layout.build(nodes, edges)
    mrs = Enum.filter(nodes, &(&1.kind == :mr))
    pred = Enum.group_by(edges, & &1.to)
    succ = Enum.group_by(edges, & &1.from)
    in_map = MapSet.new(layout.in_map)

    %{
      nodes: Map.new(nodes, &{&1.id, &1}),
      merge_requests: mrs,
      layout: layout,
      first: first(mrs),
      moves: moves(mrs),
      names: names(mrs),
      alone: alone(mrs, in_map),
      people: people(mrs),
      traces: traces(nodes, layout, edges),
      pred: pred,
      succ: succ,
      mates: mates(nodes)
    }
  end

  # Merge Requests that wait for nothing and hold others back, by how many they hold back.
  defp first(mrs) do
    mrs
    |> Enum.filter(&(&1.waits_for == [] and &1.unblocks != []))
    |> Enum.sort_by(&{-length(&1.unblocks), &1.iid})
  end

  # What each person can do now, the people with most to do first, the Merge Requests that free
  # the most others first.
  defp moves(mrs) do
    by_person =
      Enum.reduce(mrs, {[], %{}}, fn mr, acc ->
        Enum.reduce(mr.ball, acc, fn username, {order, map} ->
          order = if Map.has_key?(map, username), do: order, else: [username | order]
          {order, Map.update(map, username, [mr], &(&1 ++ [mr]))}
        end)
      end)

    {order, map} = by_person

    order
    |> Enum.reverse()
    |> Enum.map(fn username ->
      list =
        Enum.sort_by(map[username], &{-length(&1.unblocks), Layout.repo_rank(&1.repo), &1.iid})

      {username, list}
    end)
    |> Enum.sort_by(fn {_username, list} -> -length(list) end)
  end

  defp names(mrs) do
    for mr <- mrs,
        person <- [mr.author | mr.reviewers ++ mr.assignees],
        into: %{},
        do: {person.username, person.name}
  end

  defp alone(mrs, in_map) do
    alone = Enum.reject(mrs, &MapSet.member?(in_map, &1.id))
    {bots, mine} = Enum.split_with(alone, & &1.bot)

    %{
      mine: Enum.sort_by(mine, &{Layout.pair_key(&1) || "", Layout.repo_rank(&1.repo)}),
      bots: bots
    }
  end

  defp people(mrs) do
    mrs
    |> Enum.reject(& &1.bot)
    |> Enum.flat_map(&[&1.author.username | Enum.map(&1.reviewers, fn p -> p.username end)])
    |> Enum.uniq()
    |> Enum.sort()
  end

  # The same piece of work in other repositories, for each Merge Request that has any.
  defp mates(nodes) do
    Enum.reduce(Layout.pairs(nodes), %{}, fn {a, b}, acc ->
      acc |> Map.update(a.id, [b], &(&1 ++ [b])) |> Map.update(b.id, [a], &(&1 ++ [a]))
    end)
  end

  # What lights up when a card is hovered or pinned: what has to merge before it, what waits for
  # it, and the same piece of work in other repositories.
  defp traces(nodes, layout, edges) do
    up_graph = edges |> Graph.adjacency(& &1.to, & &1.from)
    down_graph = edges |> Graph.adjacency(& &1.from, & &1.to)
    mates = mates(nodes)

    for %{id: id} <- nodes, id in layout.in_map, into: %{} do
      {id,
       %{
         up: id |> Graph.reachable(up_graph) |> Enum.sort(),
         down: id |> Graph.reachable(down_graph) |> Enum.sort(),
         mates: Enum.map(Map.get(mates, id, []), & &1.id)
       }}
    end
  end
end
