defmodule Shipshit.DerivationTest do
  # The rules of the prototype `mr_graph.py`, pinned against the map it drew for the invest group.
  use ExUnit.Case, async: true

  alias Shipshit.Derivation
  alias Shipshit.Fixtures

  setup_all do
    group = Fixtures.invest_group()
    snapshot = Derivation.derive(group.merge_requests, group.group, group.held)

    {:ok,
     group: group, snapshot: snapshot, nodes: Map.new(Derivation.nodes(snapshot), &{&1.id, &1})}
  end

  test "finds the same Dependencies as the prototype, kind by kind", %{
    group: group,
    snapshot: snapshot
  } do
    found = for e <- snapshot.edges, do: {e.from, e.to, to_string(e.type)}
    expected = for e <- group.expected["edges"], do: {e["from"], e["to"], e["type"]}

    assert Enum.sort(found) == Enum.sort(expected)
    assert length(found) == 43
  end

  test "has the same open Merge Requests and Base Branches", %{snapshot: snapshot} do
    assert length(snapshot.merge_requests) == 47

    assert snapshot.base_branches |> Enum.map(& &1.id) |> Enum.sort() ==
             [
               "backend:no-ticket/lane3-base",
               "backend:no-ticket/lane3-base-evidence",
               "frontend:no-ticket/lane3-base",
               "frontend:no-ticket/lane3-base-evidence"
             ]
  end

  test "knows for each node what it unblocks and what it waits for", %{group: group, nodes: nodes} do
    for {id, expected} <- group.expected["nodes"] do
      assert nodes[id].unblocks == expected["unblocks"], "unblocks of #{id}"
      assert nodes[id].waits_for == expected["waits_for"], "waits_for of #{id}"
    end
  end

  test "gives each Merge Request the same state, ball and move as the prototype", %{
    group: group,
    nodes: nodes
  } do
    for {id, %{"state" => state} = expected} <- group.expected["nodes"] do
      assert to_string(nodes[id].state) == state, "state of #{id}"
      assert nodes[id].ball == expected["ball"], "ball of #{id}"
      assert nodes[id].move == expected["move"], "move of #{id}"
    end
  end

  test "lists, in the prototype's table, the Merge Requests to merge first", %{nodes: nodes} do
    first =
      nodes
      |> Map.values()
      |> Enum.filter(&(&1.kind == :mr and &1.waits_for == [] and &1.unblocks != []))
      |> Enum.sort_by(&{-length(&1.unblocks), &1.iid})
      |> Enum.map(&{&1.id, length(&1.unblocks)})

    assert first ==
             Enum.map(Fixtures.json!("invest_group")["expected"]["merge_first"], &List.to_tuple/1)
  end
end
