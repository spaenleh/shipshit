defmodule Shipshit.Mapping.Layout do
  @moduledoc """
  Where everything goes on the map: columns are merge order (a Merge Request sits one column
  right of the furthest one it waits for), bands are repositories, and inside a band the
  Merge Requests that stack on each other form trees, laid out one row per leaf with a parent
  centred on its children. Trees tied together by other arrows are pulled next to each other.

  Pure, and a port of the prototype's page script: the same inputs give the same pixels, which
  the LiveView draws as absolutely positioned cards and SVG paths.
  """

  alias Shipshit.Derivation.Graph

  # Card size, the gaps between cards, and the margins and heads of the canvas.
  @card_w 214
  @card_h 92
  @gap_x 52
  @gap_y 14
  @pad_left 20
  @head 34
  @band_head 32
  @band_pad 16
  # A same-ticket line between two cards in one column loops out this far to the right.
  @loop 34
  # The shortest reach of an arrow's curve.
  @min_reach 26
  # The order bands come in; any other repository follows, in name order.
  @repo_order ~w(backend frontend deployment infrastructure)
  # How many times the trees are reordered by what pulls them.
  @passes 3

  @type pos :: %{x: number(), y: number()}
  @type t :: %{
          width: number(),
          height: number(),
          card_w: pos_integer(),
          card_h: pos_integer(),
          in_map: [String.t()],
          positions: %{String.t() => pos()},
          layer: %{String.t() => non_neg_integer()},
          bands: [%{repo: String.t(), top: number(), height: number()}],
          columns: [%{index: pos_integer(), x: number(), label: String.t()}],
          curves: [%{from: String.t(), to: String.t(), type: atom(), d: String.t()}],
          tickets: [%{a: String.t(), b: String.t(), d: String.t()}]
        }

  @doc "The rank of a repository among the bands: the known ones in their order, then the rest."
  @spec repo_rank(String.t()) :: pos_integer()
  def repo_rank(repo) do
    case Enum.find_index(@repo_order, &(&1 == repo)) do
      nil -> 99
      at -> at + 1
    end
  end

  @doc """
  Lays out the nodes that take part in a Dependency. `nodes` come in the order the derivation
  sorts them, `edges` in the order they were found; both orders break ties.
  """
  @spec build([map()], [map()]) :: t()
  def build(nodes, edges) do
    by_id = Map.new(nodes, &{&1.id, &1})
    pred = group(edges, & &1.to)
    succ = group(edges, & &1.from)
    in_map = Enum.filter(nodes, &(Map.has_key?(pred, &1.id) or Map.has_key?(succ, &1.id)))
    layer = layers(in_map, pred)

    graph = %{by_id: by_id, pred: pred, succ: succ, layer: layer}
    bands = in_map |> Enum.map(& &1.repo) |> Enum.uniq() |> Enum.sort_by(&repo_rank/1)

    {positions, boxes, _top} =
      Enum.reduce(bands, {%{}, [], @head}, fn repo, {positions, boxes, top} ->
        members = Enum.filter(in_map, &(&1.repo == repo))
        {rows, count} = rows(members, repo, graph)
        y0 = top + @band_head

        positions =
          Enum.reduce(members, positions, fn n, acc ->
            Map.put(acc, n.id, %{
              x: @pad_left + layer[n.id] * (@card_w + @gap_x),
              y: y0 + rows[n.id] * (@card_h + @gap_y)
            })
          end)

        height = @band_head + count * (@card_h + @gap_y) - @gap_y + @band_pad
        {positions, [%{repo: repo, top: top, height: height} | boxes], top + height}
      end)

    boxes = Enum.reverse(boxes)
    layers = (layer |> Map.values() |> Enum.max(fn -> 0 end)) + 1
    height = Enum.reduce(boxes, @head, &(&1.height + &2))

    %{
      width: @pad_left * 2 + layers * (@card_w + @gap_x) - @gap_x,
      height: height,
      card_w: @card_w,
      card_h: @card_h,
      in_map: Enum.map(in_map, & &1.id),
      positions: positions,
      layer: layer,
      bands: boxes,
      columns: columns(layers),
      curves: Enum.map(edges, &curve(&1, positions)),
      tickets: tickets(nodes, positions, pred)
    }
  end

  defp group(edges, key) do
    edges |> Enum.group_by(key) |> Map.new()
  end

  defp columns(layers) do
    for i <- 0..(layers - 1) do
      label = Enum.at(["waits for nothing", "after column 1"], i, "")
      %{index: i + 1, x: @pad_left + i * (@card_w + @gap_x), label: label}
    end
  end

  # ---- columns: the longest chain of Merge Requests to wait for, before this one

  defp layers(in_map, pred) do
    Enum.reduce(in_map, %{}, fn n, memo -> n.id |> layer_of(pred, memo) |> elem(1) end)
  end

  defp layer_of(id, pred, memo) do
    case memo do
      %{^id => layer} ->
        {layer, memo}

      _unknown ->
        # Marked first, so a cycle (cut before this, but never trusted) ends instead of looping.
        memo = Map.put(memo, id, 0)

        {deepest, memo} =
          pred
          |> Map.get(id, [])
          |> Enum.reduce({-1, memo}, fn edge, {deepest, memo} ->
            {layer, memo} = layer_of(edge.from, pred, memo)
            {max(deepest, layer), memo}
          end)

        {deepest + 1, Map.put(memo, id, deepest + 1)}
    end
  end

  # ---- rows: trees of stacked Merge Requests, one band at a time

  defp rows(members, repo, graph) do
    ids = MapSet.new(members, & &1.id)
    parent = parents(members, repo, graph)

    kids =
      Enum.reduce(members, %{}, fn n, acc ->
        case Map.fetch(parent, n.id) do
          {:ok, p} -> Map.update(acc, p, [n.id], &(&1 ++ [n.id]))
          :error -> acc
        end
      end)

    roots = for n <- members, not Map.has_key?(parent, n.id), do: n.id
    root_of = fn id -> root_of(id, parent) end

    ctx = %{members: members, ids: ids, repo: repo, kids: kids, root_of: root_of, graph: graph}
    laid = place(roots, kids)

    {_roots, {rows, count}} =
      Enum.reduce(1..@passes, {roots, laid}, fn _pass, {roots, laid} ->
        roots = reorder(roots, laid, ctx)
        {roots, place(roots, kids)}
      end)

    {Map.new(rows, & &1), count}
  end

  # The parent of a Merge Request in the band: the Merge Request it waits for in the same
  # repository, the lowest column first, a stack before a description.
  defp parents(members, repo, graph) do
    Enum.reduce(members, %{}, fn n, acc ->
      candidates =
        graph.pred
        |> Map.get(n.id, [])
        |> Enum.filter(&(graph.by_id[&1.from].repo == repo))
        |> Enum.sort_by(&{-graph.layer[&1.from], &1.type == :needs})

      case candidates do
        [first | _] -> Map.put(acc, n.id, first.from)
        [] -> acc
      end
    end)
  end

  defp root_of(id, parent) do
    case parent do
      %{^id => up} -> root_of(up, parent)
      _root -> id
    end
  end

  # One row per leaf, a parent halfway between its first and last child.
  defp place(roots, kids),
    do: Enum.reduce(roots, {%{}, 0}, fn root, acc -> walk(root, kids, acc) end)

  defp walk(id, kids, {rows, cur}) do
    case Map.get(kids, id, []) do
      [] ->
        {Map.put(rows, id, cur), cur + 1}

      children ->
        {rows, cur} =
          Enum.reduce(children, {rows, cur}, fn child, acc -> walk(child, kids, acc) end)

        {Map.put(rows, id, (rows[List.first(children)] + rows[List.last(children)]) / 2), cur}
    end
  end

  # Trees tied together by other arrows go next to each other: each root is scored by the
  # average row of what ties it, and the roots are sorted by score.
  defp reorder(roots, {rows, _count}, ctx) do
    pulls = Enum.reduce(ctx.members, Map.new(roots, &{&1, []}), &pull(&1, &2, rows, ctx))

    Enum.sort_by(roots, fn root ->
      case pulls[root] do
        [] -> rows[root]
        pull -> Enum.sum(pull) / length(pull)
      end
    end)
  end

  # What ties the tree of `n` to the other trees of the band: the rows of the other ends of its arrows.
  defp pull(n, pulls, rows, ctx) do
    root = ctx.root_of.(n.id)

    (Map.get(ctx.graph.pred, n.id, []) ++ Map.get(ctx.graph.succ, n.id, []))
    |> Enum.map(&if(&1.from == n.id, do: &1.to, else: &1.from))
    |> Enum.filter(&(MapSet.member?(ctx.ids, &1) and ctx.root_of.(&1) != root))
    |> Enum.reduce(pulls, fn other, acc -> Map.update!(acc, root, &(&1 ++ [rows[other]])) end)
  end

  # ---- arrows

  defp curve(edge, positions) do
    p = positions[edge.from]
    q = positions[edge.to]
    d = path(p.x + @card_w, p.y + @card_h / 2, q.x - 1, q.y + @card_h / 2)
    %{from: edge.from, to: edge.to, type: edge.type, d: d}
  end

  defp path(x1, y1, x2, y2) do
    dx = max(@min_reach, (x2 - x1) / 2)
    "M#{n(x1)} #{n(y1)}C#{n(x1 + dx)} #{n(y1)} #{n(x2 - dx)} #{n(y2)} #{n(x2)} #{n(y2)}"
  end

  # The same ticket in another repository, with no arrow between the two, drawn as a dotted line.
  defp tickets(nodes, positions, pred) do
    for {a, b} <- pairs(nodes),
        Map.has_key?(positions, a.id) and Map.has_key?(positions, b.id),
        not related?(a.id, b.id, pred) do
      %{a: a.id, b: b.id, d: ticket_path(positions[a.id], positions[b.id])}
    end
  end

  @doc """
  Every two Merge Requests that are the same piece of work (the same ticket, or branch name when
  there is none) in two repositories, whether or not they are on the map.
  """
  @spec pairs([map()]) :: [{map(), map()}]
  def pairs(nodes) do
    mrs = Enum.filter(nodes, &(&1.kind == :mr))

    for {a, i} <- Enum.with_index(mrs),
        b <- Enum.drop(mrs, i + 1),
        pair_key(a) != nil and pair_key(a) == pair_key(b) and a.repo != b.repo,
        do: {a, b}
  end

  defp related?(a, b, pred),
    do: MapSet.member?(ancestors(a, pred), b) or MapSet.member?(ancestors(b, pred), a)

  defp ancestors(id, pred) do
    graph = Map.new(pred, fn {to, edges} -> {to, Enum.map(edges, & &1.from)} end)
    Graph.reachable(id, graph)
  end

  defp ticket_path(p, q) do
    {l, r} = if p.x <= q.x, do: {p, q}, else: {q, p}
    ly = l.y + @card_h / 2
    ry = r.y + @card_h / 2

    if l.x == r.x do
      "M#{n(l.x + @card_w)} #{n(ly)}C#{n(l.x + @card_w + @loop)} #{n(ly)} #{n(r.x + @card_w + @loop)} #{n(ry)} #{n(r.x + @card_w)} #{n(ry)}"
    else
      path(l.x + @card_w, ly, r.x, ry)
    end
  end

  @doc "The key two Merge Requests share when they are the same piece of work in two repositories."
  @spec pair_key(map()) :: String.t() | nil
  def pair_key(%{kind: :mr, bot: true}), do: nil
  def pair_key(%{kind: :mr} = node), do: node.ticket || node.source
  def pair_key(_base), do: nil

  @doc "A number as a path or a style shows it: no trailing `.0`, at most two decimals."
  @spec fmt(number()) :: String.t()
  def fmt(value), do: n(value)

  defp n(value) when is_integer(value), do: Integer.to_string(value)

  defp n(value) when is_float(value) do
    if value == Float.round(value),
      do: value |> trunc() |> Integer.to_string(),
      else: Float.to_string(Float.round(value, 2))
  end
end
