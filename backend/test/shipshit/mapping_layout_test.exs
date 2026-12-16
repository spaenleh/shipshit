defmodule Shipshit.Mapping.LayoutTest do
  # The layout of the invest group, against what the prototype's page script computed for the
  # same Merge Requests (test/fixtures/invest_layout.json, from running that script on its data).
  use ExUnit.Case, async: true

  alias Shipshit.Derivation
  alias Shipshit.Fixtures
  alias Shipshit.Mapping.Layout

  setup_all do
    group = Fixtures.invest_group()
    snapshot = Derivation.derive(group.merge_requests, group.group, group.held)
    # The edges in the order the prototype found them: it depends on the order GitLab listed the
    # Merge Requests in, which a fixture sorted by number can't reproduce, and the layout uses it.
    edges =
      for e <- group.expected["edges"],
          do: %{from: e["from"], to: e["to"], type: String.to_atom(e["type"])}

    # Likewise for the nodes: a Base Branch comes where its first Merge Request put it.
    order = Map.new(Enum.with_index(group.expected["node_order"]))
    nodes = snapshot |> Derivation.nodes() |> Enum.sort_by(&order[&1.id])
    layout = Layout.build(nodes, edges)
    {:ok, layout: layout, expected: Fixtures.json!("invest_layout")}
  end

  test "puts every card where the prototype did", %{layout: layout, expected: expected} do
    assert map_size(layout.positions) == map_size(expected["positions"])

    for {id, [x, y]} <- expected["positions"] do
      assert_in_delta layout.positions[id].x, x, 0.01, "x of #{id}"
      assert_in_delta layout.positions[id].y, y, 0.01, "y of #{id}"
    end
  end

  test "sizes the canvas and the repository bands as the prototype did", %{
    layout: layout,
    expected: expected
  } do
    assert layout.width == expected["width"]
    assert layout.height == expected["height"]

    bands = for b <- layout.bands, do: %{"band" => b.repo, "top" => b.top, "h" => b.height}
    assert bands == expected["bands"]
  end

  test "puts each card in the column after the ones it waits for", %{
    layout: layout,
    expected: expected
  } do
    assert layout.layer == expected["layer"]
  end

  test "draws the same arrows and the same-ticket lines", %{layout: layout, expected: expected} do
    arrows =
      for c <- layout.curves,
          do: %{"from" => c.from, "to" => c.to, "type" => to_string(c.type), "d" => c.d}

    tickets = for t <- layout.tickets, do: %{"a" => t.a, "b" => t.b, "d" => t.d}

    assert Enum.sort(arrows) == Enum.sort(expected["curves"])
    assert Enum.sort(tickets) == Enum.sort(expected["tickets"])
  end
end
