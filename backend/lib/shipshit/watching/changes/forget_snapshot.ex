defmodule Shipshit.Watching.Changes.ForgetSnapshot do
  @moduledoc """
  Deletes the snapshot (Merge Requests, Base Branches and Dependencies) when a Group is chosen:
  what was fetched for the earlier Group says nothing about the new one.
  """

  use Ash.Resource.Change

  alias Shipshit.Watching.SnapshotRows

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    Ash.Changeset.after_action(changeset, fn _changeset, group ->
      with :ok <- SnapshotRows.clear(), do: {:ok, group}
    end)
  end
end
