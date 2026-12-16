defmodule Shipshit.Watching.Changes.ReplaceSnapshot do
  @moduledoc """
  The Refresh: fetches the Group before the transaction starts (it blocks on the network and
  SQLite has one writer), then, inside it, replaces the stored snapshot and stamps the time. A
  failed fetch fails the action before anything is written, so the old snapshot stays.
  """

  use Ash.Resource.Change

  alias Shipshit.Refresh
  alias Shipshit.Watching.SnapshotRows

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    changeset
    |> Ash.Changeset.before_transaction(&fetch/1)
    |> Ash.Changeset.force_change_attribute(
      :refreshed_at,
      DateTime.truncate(DateTime.utc_now(), :second)
    )
    |> Ash.Changeset.after_action(fn changeset, group ->
      with :ok <- SnapshotRows.replace(changeset.context.snapshot), do: {:ok, group}
    end)
  end

  defp fetch(changeset) do
    group = changeset.data

    case Refresh.snapshot(group.host, group.path) do
      {:ok, snapshot} ->
        Ash.Changeset.set_context(changeset, %{snapshot: snapshot})

      # The field says what is wrong, so the caller can ask for a token instead of only showing it.
      {:error, {:no_access, message}} ->
        Ash.Changeset.add_error(changeset, field: :token, message: message)

      {:error, message} ->
        Ash.Changeset.add_error(changeset, field: :host, message: message)
    end
  end
end
