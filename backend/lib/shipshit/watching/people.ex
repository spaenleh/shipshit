defmodule Shipshit.Watching.People do
  @moduledoc """
  People as stored (JSON, so string keys) and as the derivation reads them (`%{username:, name:}`).
  """

  @doc "A person with atom keys."
  @spec atomize(map()) :: %{username: String.t(), name: String.t()}
  def atomize(%{"username" => username, "name" => name}), do: %{username: username, name: name}
  def atomize(%{username: _username, name: _name} = person), do: person
end
