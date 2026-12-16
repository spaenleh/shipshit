defmodule Shipshit.DataCase do
  @moduledoc """
  The setup for tests that use the domain: the real database, emptied before each test.

  Tests using it must not run async, since they share the one database.
  """

  use ExUnit.CaseTemplate

  alias Shipshit.Forge.Fake

  setup do
    Shipshit.DataCase.empty_tables()
    Fake.reset()
    :ok
  end

  @doc "Deletes the Group and its snapshot."
  @spec empty_tables() :: :ok
  def empty_tables do
    # Straight to the tables: tests must start clean, and the domain has no way to delete a Group.
    Enum.each(
      ["dependencies", "base_branches", "merge_requests", "groups"],
      &Shipshit.Repo.query!("delete from #{&1}")
    )
  end
end
