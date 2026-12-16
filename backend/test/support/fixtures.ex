defmodule Shipshit.Fixtures do
  @moduledoc """
  The JSON fixtures of `test/fixtures`: the real shape of the `my-team/my-project` group (people,
  titles and hosts made up, the branches, numbers and sentences kept), as the Forge-neutral
  Merge Requests the derivation takes, and the map the prototype drew from it.
  """

  alias Shipshit.Forge.MergeRequest

  @dir Path.expand("../fixtures", __DIR__)

  @doc "The decoded JSON of `test/fixtures/<name>.json`."
  @spec json!(String.t()) :: map()
  def json!(name), do: @dir |> Path.join(name <> ".json") |> File.read!() |> Jason.decode!()

  @doc "The Merge Requests of the invest group, and what each Base Branch holds."
  @spec invest_group() :: %{
          group: String.t(),
          merge_requests: [MergeRequest.t()],
          held: map(),
          expected: map()
        }
  def invest_group do
    json = json!("invest_group")

    %{
      group: json["group"],
      merge_requests: Enum.map(json["merge_requests"], &merge_request/1),
      held: Map.new(json["held"], fn {key, iids} -> {key(key), iids} end),
      expected: json["expected"]
    }
  end

  defp key(text) do
    [project, branch] = String.split(text, "|", parts: 2)
    {String.to_integer(project), branch}
  end

  @doc "A Forge-neutral Merge Request from its JSON object."
  @spec merge_request(map()) :: MergeRequest.t()
  def merge_request(json) do
    # The struct's field names must exist as atoms before the JSON's keys are turned into them.
    Code.ensure_loaded!(MergeRequest)

    fields =
      json
      |> Map.new(fn {key, value} -> {String.to_existing_atom(key), value} end)
      |> Map.update!(:author, &person/1)
      |> Map.update(:assignees, [], &Enum.map(&1, fn p -> person(p) end))
      |> Map.update(:reviewers, [], &Enum.map(&1, fn p -> person(p) end))
      |> Map.update(:approved_by, [], &Enum.map(&1, fn p -> person(p) end))

    struct!(MergeRequest, fields)
  end

  defp person(%{"username" => username, "name" => name}), do: %{username: username, name: name}
end
