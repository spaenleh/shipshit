defmodule Shipshit.Derivation.Graph do
  @moduledoc """
  What the Dependencies say about each node: the Merge Requests it unblocks (everything that
  waits, however indirectly, for it), the ones it waits for, and, for a Merge Request, its
  state and whose move it is (`Shipshit.Derivation.State`).
  """

  alias Shipshit.Derivation.State

  @doc """
  `nodes` with `:unblocks`, `:waits_for` (the ids of Merge Requests, sorted) and, on a Merge
  Request, `:state`, `:ball` and `:move`.
  """
  @spec annotate([map()], [map()]) :: [map()]
  def annotate(nodes, edges) do
    succ = adjacency(edges, & &1.from, & &1.to)
    pred = adjacency(edges, & &1.to, & &1.from)
    mr_ids = for %{kind: :mr, id: id} <- nodes, into: MapSet.new(), do: id

    for node <- nodes do
      unblocks = closure(node.id, succ, mr_ids)
      waits_for = closure(node.id, pred, mr_ids)
      node = Map.merge(node, %{unblocks: unblocks, waits_for: waits_for})
      if node.kind == :mr, do: Map.merge(node, State.of(node, waits_for)), else: node
    end
  end

  @doc "Every node reachable from `id` through `graph`, `id` excluded unless it is on a cycle."
  @spec reachable(String.t(), %{String.t() => [String.t()]}) :: MapSet.t(String.t())
  def reachable(id, graph), do: visit(Map.get(graph, id, []), graph, MapSet.new())

  @doc "A map from each node to the nodes it points at, for `edges`."
  @spec adjacency([map()], (map() -> String.t()), (map() -> String.t())) :: %{
          String.t() => [String.t()]
        }
  def adjacency(edges, key, value) do
    Enum.reduce(edges, %{}, fn edge, acc ->
      Map.update(acc, key.(edge), [value.(edge)], &[value.(edge) | &1])
    end)
  end

  defp closure(id, graph, mr_ids) do
    id |> reachable(graph) |> Enum.filter(&MapSet.member?(mr_ids, &1)) |> Enum.sort()
  end

  defp visit([], _graph, seen), do: seen

  defp visit([node | rest], graph, seen) do
    if MapSet.member?(seen, node),
      do: visit(rest, graph, seen),
      else: visit(Map.get(graph, node, []) ++ rest, graph, MapSet.put(seen, node))
  end
end
