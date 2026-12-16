defmodule Shipshit.Derivation do
  @moduledoc """
  From what a Forge reports about the open Merge Requests of a Group to the map's facts: the
  Merge Requests, the Base Branches and the Dependencies between them.

  This is the port of the prototype `mr_graph.py`; its rules live in the modules below, all
  pure:

    * `Shipshit.Derivation.Dependencies`: which Merge Request waits for which, and why.
    * `Shipshit.Derivation.Descriptions`: the sentences of a description that declare a wait.
    * `Shipshit.Derivation.Reduction`: cutting cycles and dropping implied Dependencies.
    * `Shipshit.Derivation.Graph`, `Shipshit.Derivation.State`: what each one unblocks, waits for, and
      whose move it is.
  """

  alias Shipshit.Derivation.Dependencies
  alias Shipshit.Derivation.Graph
  alias Shipshit.Derivation.Reduction
  alias Shipshit.Forge.MergeRequest

  @typedoc "What is stored for a Group: no states yet, those are derived when read."
  @type snapshot :: %{
          merge_requests: [map()],
          base_branches: [map()],
          edges: [map()],
          dropped: [Reduction.dropped()]
        }

  @doc """
  Which Base Branches the Forge must be asked about before `derive/3` (see
  `Shipshit.Derivation.Dependencies.base_lookups/1`).
  """
  @spec base_lookups([MergeRequest.t()]) :: [Dependencies.base_lookup()]
  defdelegate base_lookups(merge_requests), to: Dependencies

  @doc """
  The snapshot of the Group at `group_path`: Dependencies found, cycles cut and implied ones
  dropped. `held` says what each Base Branch holds.
  """
  @spec derive([MergeRequest.t()], String.t(), Dependencies.held()) :: snapshot()
  def derive(merge_requests, group_path, held) do
    found = Dependencies.build(merge_requests, group_path, held)
    {edges, dropped} = Reduction.reduce(found.edges)
    %{found | edges: edges} |> Map.put(:dropped, dropped)
  end

  @doc """
  Every node of the snapshot with what its Dependencies say (`Shipshit.Derivation.Graph.annotate/2`),
  sorted by repository then number, a Base Branch before the Merge Requests of its repository.
  """
  @spec nodes(snapshot()) :: [map()]
  def nodes(%{merge_requests: mrs, base_branches: bases, edges: edges}) do
    (mrs ++ bases)
    |> Graph.annotate(edges)
    |> Enum.sort_by(&{&1.repo, Map.get(&1, :iid, 0)})
  end
end
