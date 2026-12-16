defmodule Shipshit.Watching do
  @moduledoc """
  The Ash domain for watching a Group's open Merge Requests: which Group is watched, the
  snapshot of its Merge Requests, Base Branches and Dependencies as of the last Refresh, and the
  map that snapshot makes.

  Its code interface is the single entry point to the logic. LiveView calls it and never touches
  the repo or the database. State changes only through its actions, named after the glossary's
  verbs: `watch` a Group, `refresh` it.
  """

  use Ash.Domain, otp_app: :shipshit

  alias Shipshit.Derivation
  alias Shipshit.Forge.TokenStore
  alias Shipshit.Watching.BaseBranch
  alias Shipshit.Watching.Dependency
  alias Shipshit.Watching.Group
  alias Shipshit.Watching.MergeRequest
  alias Shipshit.Watching.Snapshot

  resources do
    resource Group do
      define :watch, action: :watch, args: [:host, :path]
      define :refresh, action: :refresh
      define :get_group, action: :read, get?: true, not_found_error?: false
    end

    resource MergeRequest
    resource BaseBranch
    resource Dependency
  end

  @doc """
  The Group being watched, or `nil` before the user has chosen one (the app asks on first run).
  """
  @spec watched_group() :: Group.t() | nil
  def watched_group do
    {:ok, group} = get_group()
    group
  end

  @doc """
  Fetches the watched Group from GitLab and replaces the stored snapshot, all or nothing: when
  GitLab can't be reached, or answers with an error, the previous snapshot stays.

  Blocks on the network; callers run it in a task. The error is worded for the person who has to
  act on it.
  """
  @spec refresh_group() :: {:ok, Group.t()} | {:error, String.t() | {:no_access, String.t()}}
  def refresh_group do
    case watched_group() do
      nil ->
        {:error, "no group is watched yet; choose one first"}

      group ->
        case refresh(group) do
          {:ok, group} -> {:ok, group}
          {:error, error} -> {:error, refresh_error(error)}
        end
    end
  end

  # An error on `:token` is GitLab refusing every token we have, or us having none.
  defp refresh_error(%{errors: errors} = error) do
    case Enum.find(errors, &(Map.get(&1, :field) == :token)) do
      nil -> Exception.message(error)
      access -> {:no_access, access.message}
    end
  end

  @doc """
  Stores a personal access token the user pasted for `host`, kept in the state directory for that
  host only (see `Shipshit.Forge.TokenStore`). Errors say what is wrong with what was pasted.
  """
  @spec save_token(String.t(), String.t()) :: :ok | {:error, String.t()}
  defdelegate save_token(host, token), to: TokenStore, as: :save

  @doc "The last characters of the token stored for `host`, as `…abcd`, or `nil` when none is."
  @spec token_hint(String.t()) :: String.t() | nil
  defdelegate token_hint(host), to: TokenStore, as: :hint

  @doc """
  The map of the watched Group as of its last Refresh: the Merge Requests and Base Branches
  with what their Dependencies say (what each unblocks, waits for, whose move it is), and the
  Dependencies. `nil` while no Group is watched; a Group never refreshed has an empty map.
  """
  @spec current_snapshot() :: Snapshot.t() | nil
  def current_snapshot do
    with %Group{} = group <- watched_group() do
      stored = %{
        merge_requests: Enum.map(Ash.read!(MergeRequest), &MergeRequest.to_node/1),
        base_branches: Enum.map(Ash.read!(BaseBranch), &BaseBranch.to_node/1),
        edges:
          Dependency
          |> Ash.Query.sort(:position)
          |> Ash.read!()
          |> Enum.map(&Dependency.to_edge/1)
      }

      %Snapshot{group: group, nodes: Derivation.nodes(stored), edges: stored.edges}
    end
  end
end
