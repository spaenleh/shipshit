defmodule Shipshit.Derivation.Edges do
  @moduledoc """
  An insertion-ordered set of Dependencies between two nodes, one per `{from, to}` pair.

  The order matters: cycle cutting and reduction visit the Dependencies in the order they were
  found, as the prototype did, so the same group reduces to the same map.
  """

  @typedoc "How a Merge Request comes to wait for another."
  @type kind :: :stack | :base | :holds | :needs

  @type edge :: %{from: String.t(), to: String.t(), type: kind(), quote: String.t() | nil}

  @opaque t :: %__MODULE__{
            by_pair: %{{String.t(), String.t()} => edge()},
            order: [{String.t(), String.t()}]
          }

  defstruct by_pair: %{}, order: []

  # A Dependency a description declares is weaker than one the branches prove: when both name
  # the same pair, the branches win.
  @rank %{stack: 0, base: 0, holds: 0, needs: 1}

  @doc "An empty set."
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  Adds `from` -> `to` unless it is a Dependency on itself or on a node `known?` doesn't know.
  An existing one for the same pair is replaced only by a stronger kind, and keeps its place.
  """
  @spec add(t(), String.t() | nil, String.t(), kind(), String.t() | nil, (String.t() | nil ->
                                                                            boolean())) :: t()
  def add(%__MODULE__{} = edges, from, to, kind, quote_text, known?) do
    cond do
      from == to or not known?.(from) or not known?.(to) ->
        edges

      stronger?(edges, {from, to}, kind) ->
        put(edges, %{from: from, to: to, type: kind, quote: quote_text})

      true ->
        edges
    end
  end

  defp stronger?(edges, pair, kind) do
    case edges.by_pair do
      %{^pair => current} -> @rank[kind] < @rank[current.type]
      _none -> true
    end
  end

  defp put(edges, %{from: from, to: to} = edge) do
    pair = {from, to}
    order = if Map.has_key?(edges.by_pair, pair), do: edges.order, else: [pair | edges.order]
    %{edges | by_pair: Map.put(edges.by_pair, pair, edge), order: order}
  end

  @doc "The Dependencies in the order they were found."
  @spec to_list(t()) :: [edge()]
  def to_list(%__MODULE__{by_pair: by_pair, order: order}) do
    order |> Enum.reverse() |> Enum.map(&Map.fetch!(by_pair, &1))
  end

  @doc "A set holding `edges`, in that order."
  @spec from_list([edge()]) :: t()
  def from_list(edges) do
    Enum.reduce(edges, new(), fn edge, acc -> put(acc, edge) end)
  end
end
