defmodule Shipshit do
  @moduledoc """
  Shipshit's backend: the dependency map of a GitLab group's open Merge Requests, and the
  Window that shows it.

  The logic is the `Shipshit.Watching` domain, kept in a SQLite database in the state directory
  (`Shipshit.StateDir`). `ShipshitWeb` serves the Window over loopback.
  """
end
