defmodule Shipshit.Watching.SnapshotRows do
  @moduledoc """
  Writes a derived snapshot into the snapshot resources, replacing what they held. Called from
  inside the Group's actions' transaction, so the replacement is atomic.
  """

  alias Shipshit.Watching.BaseBranch
  alias Shipshit.Watching.Dependency
  alias Shipshit.Watching.MergeRequest

  @doc "Deletes every Merge Request, Base Branch and Dependency."
  @spec clear() :: :ok | {:error, Exception.t()}
  def clear do
    Enum.reduce_while([Dependency, BaseBranch, MergeRequest], :ok, fn resource, :ok ->
      case Ash.bulk_destroy(resource, :destroy, %{},
             strategy: :stream,
             return_errors?: true,
             authorize?: false
           ) do
        %Ash.BulkResult{status: :success} -> {:cont, :ok}
        %Ash.BulkResult{errors: errors} -> {:halt, {:error, Ash.Error.to_ash_error(errors)}}
      end
    end)
  end

  @doc "Replaces the stored snapshot with `snapshot`."
  @spec replace(Shipshit.Derivation.snapshot()) :: :ok | {:error, Exception.t()}
  def replace(snapshot) do
    with :ok <- clear(),
         :ok <-
           insert(MergeRequest, Enum.map(snapshot.merge_requests, &MergeRequest.attributes/1)),
         :ok <- insert(BaseBranch, Enum.map(snapshot.base_branches, &BaseBranch.attributes/1)) do
      edges = snapshot.edges |> Enum.with_index() |> Enum.map(&Dependency.attributes/1)
      insert(Dependency, edges)
    end
  end

  defp insert(_resource, []), do: :ok

  defp insert(resource, inputs) do
    case Ash.bulk_create(inputs, resource, :record, return_errors?: true, authorize?: false) do
      %Ash.BulkResult{status: :success} -> :ok
      %Ash.BulkResult{errors: errors} -> {:error, Ash.Error.to_ash_error(errors)}
    end
  end
end
