defmodule Shipshit.Derivation.Reduction do
  @moduledoc """
  Makes the Dependencies into a map that can be laid out and read.

  Two things happen, in this order:

    1. A cycle (two descriptions that wait on each other) would hang the layout, so one
       direction of it is cut: only a `:needs` Dependency, since the branches can't disagree
       with themselves. Those declared in descriptions are examined first.
    2. A `:needs` or `:holds` Dependency that a longer path already implies is dropped
       (a transitive reduction), so the map shows "C waits for B waits for A" and not also
       "C waits for A".
  """

  alias Shipshit.Derivation.Edges

  @typedoc "What was dropped: `{from, to, reason}`, for the log."
  @type dropped :: {String.t(), String.t(), :cycle | :implied}

  @doc """
  Cuts the cycles and drops the implied Dependencies of `edges`. Returns what is left, in the
  order they were found, and what was dropped.
  """
  @spec reduce([Edges.edge()]) :: {[Edges.edge()], [dropped()]}
  def reduce(edges) do
    keys = Enum.map(edges, &{&1.from, &1.to})
    by_pair = Map.new(edges, &{{&1.from, &1.to}, &1})
    succ = successors(keys)

    # `Enum.sort_by` is stable: the needs first, each group in the order found.
    cycle_order = Enum.sort_by(keys, &(by_pair[&1].type != :needs))

    {by_pair, succ, cut} =
      Enum.reduce(cycle_order, {by_pair, succ, []}, fn {from, to} = key, {by_pair, succ, cut} ->
        if by_pair[key].type == :needs and reachable?(succ, to, from, nil),
          do: {Map.delete(by_pair, key), remove(succ, key), [{from, to, :cycle} | cut]},
          else: {by_pair, succ, cut}
      end)

    {by_pair, _succ, implied} =
      Enum.reduce(keys, {by_pair, succ, []}, fn {from, to} = key, {by_pair, succ, implied} ->
        with %{type: type} when type in [:needs, :holds] <- by_pair[key],
             true <- reachable?(succ, from, to, key) do
          {Map.delete(by_pair, key), remove(succ, key), [{from, to, :implied} | implied]}
        else
          _kept -> {by_pair, succ, implied}
        end
      end)

    kept = for key <- keys, edge = by_pair[key], do: edge
    {kept, Enum.reverse(cut) ++ Enum.reverse(implied)}
  end

  defp successors(keys) do
    Enum.reduce(keys, %{}, fn {from, to}, acc ->
      Map.update(acc, from, MapSet.new([to]), &MapSet.put(&1, to))
    end)
  end

  defp remove(succ, {from, to}), do: Map.update!(succ, from, &MapSet.delete(&1, to))

  # Whether `to` can be reached from `from`, not counting the single edge `skip` out of `from`.
  defp reachable?(succ, from, to, skip) do
    start = for next <- Map.get(succ, from, []), {from, next} != skip, do: next
    walk(start, MapSet.new(), succ, to)
  end

  defp walk([], _seen, _succ, _to), do: false
  defp walk([to | _], _seen, _succ, to), do: true

  defp walk([node | rest], seen, succ, to) do
    if MapSet.member?(seen, node),
      do: walk(rest, seen, succ, to),
      else: walk(Enum.to_list(Map.get(succ, node, [])) ++ rest, MapSet.put(seen, node), succ, to)
  end
end
