defmodule Shipshit.Watching.Snapshot do
  @moduledoc """
  The watched Group as of its last Refresh, ready to be drawn: its nodes (Merge Requests and
  Base Branches, with what they unblock and wait for) and its Dependencies.
  """

  @type t :: %__MODULE__{group: struct(), nodes: [map()], edges: [map()]}

  @enforce_keys [:group, :nodes, :edges]
  defstruct [:group, :nodes, :edges]
end
