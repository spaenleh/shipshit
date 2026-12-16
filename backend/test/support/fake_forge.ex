defmodule Shipshit.Forge.Fake do
  @moduledoc """
  A Forge for tests, behind the `Shipshit.Forge` behaviour: the Merge Requests of a group that a
  test programs (usually from a JSON fixture, see `Shipshit.Fixtures`), what Base Branches hold,
  and a failure it makes any call answer.

  Tests configure it as the adapter (`config/test.exs`), so no test reaches a real GitLab. It is
  one process for the whole suite: `reset/0` in `setup`, and no async tests.
  """

  @behaviour Shipshit.Forge

  use Agent

  @doc false
  def start_link(_opts), do: Agent.start_link(&initial/0, name: __MODULE__)

  defp initial, do: %{groups: %{}, held: %{}, failure: nil, calls: []}

  @doc "Forgets every group, failure and call."
  @spec reset() :: :ok
  def reset, do: Agent.update(__MODULE__, fn _ -> initial() end)

  @doc "Makes `merge_requests` what GitLab answers for the group at `path`."
  @spec put_group(String.t(), [Shipshit.Forge.MergeRequest.t()], map()) :: :ok
  def put_group(path, merge_requests, held \\ %{}) do
    Agent.update(__MODULE__, fn state ->
      %{
        state
        | groups: Map.put(state.groups, path, merge_requests),
          held: Map.merge(state.held, held)
      }
    end)
  end

  @doc "Makes every call answer `{:error, reason}`."
  @spec fail(Shipshit.Forge.reason()) :: :ok
  def fail(reason), do: Agent.update(__MODULE__, &%{&1 | failure: reason})

  @doc "The calls made, oldest first."
  @spec calls() :: [tuple()]
  def calls, do: Agent.get(__MODULE__, &Enum.reverse(&1.calls))

  @doc "Makes the credentials count as `username`'s, from `source`, for `check_access/1`."
  @spec put_access(String.t(), atom()) :: :ok
  def put_access(username, source \\ :stored),
    do: Agent.update(__MODULE__, &Map.put(&1, :access, %{username: username, source: source}))

  @impl Shipshit.Forge
  def check_access(host) do
    Agent.get_and_update(__MODULE__, fn state ->
      state = %{state | calls: [{:check_access, host.host} | state.calls]}

      reply =
        cond do
          state.failure -> {:error, state.failure}
          state[:access] -> {:ok, state.access}
          true -> {:error, {:no_credentials, host.host}}
        end

      {reply, state}
    end)
  end

  @impl Shipshit.Forge
  def merge_requests(host, path) do
    Agent.get_and_update(__MODULE__, fn state ->
      state = %{state | calls: [{:merge_requests, host.host, path} | state.calls]}

      reply =
        with nil <- state.failure,
             {:ok, mrs} <- Map.fetch(state.groups, path) do
          {:ok, mrs}
        else
          :error -> {:error, {:not_found, "the group #{path}"}}
          reason -> {:error, reason}
        end

      {reply, state}
    end)
  end

  @impl Shipshit.Forge
  def held_merge_requests(host, lookup) do
    Agent.get_and_update(__MODULE__, fn state ->
      state = %{state | calls: [{:held_merge_requests, host.host, lookup.branch} | state.calls]}
      {{:ok, Map.get(state.held, {lookup.project_id, lookup.branch}, [])}, state}
    end)
  end
end
