defmodule Shipshit.Watching.Changes.TidyGroup do
  @moduledoc """
  Makes what the user typed for a Group usable: the host without a scheme or a trailing slash,
  the path without slashes around it. What is left empty is refused by the attributes' own
  requirement.
  """

  use Ash.Resource.Change

  @impl Ash.Resource.Change
  def change(changeset, _opts, _context) do
    changeset
    |> tidy(:host, &host/1)
    |> tidy(:path, &String.trim(&1, "/"))
  end

  defp tidy(changeset, field, fun) do
    case Ash.Changeset.get_attribute(changeset, field) do
      value when is_binary(value) ->
        Ash.Changeset.force_change_attribute(changeset, field, value |> String.trim() |> fun.())

      _unset ->
        changeset
    end
  end

  defp host(value), do: value |> String.replace(~r{^[a-z]+://}i, "") |> String.trim_trailing("/")
end
