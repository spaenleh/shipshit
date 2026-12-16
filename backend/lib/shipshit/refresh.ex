defmodule Shipshit.Refresh do
  @moduledoc """
  Fetching a Group and deriving its snapshot: the Forge's Merge Requests, what each Base Branch
  holds, then `Shipshit.Derivation`. Blocks on the network. Writes nothing.
  """

  alias Shipshit.Derivation
  alias Shipshit.Forge
  alias Shipshit.Forge.Host

  require Logger

  # How many Base Branches are looked up at once.
  @concurrency 8

  @doc """
  The derived snapshot of the Group at `path` on `host`, or the error worded for the user. A
  failure to get in (no token, or every token refused) is `{:error, {:no_access, message}}`, which
  the page answers by asking for a token.
  """
  @spec snapshot(String.t(), String.t()) ::
          {:ok, Derivation.snapshot()} | {:error, String.t() | {:no_access, String.t()}}
  def snapshot(host_name, path) do
    host = %Host{host: host_name, api_base: api_bases()[host_name]}

    case Forge.merge_requests(host, path) do
      {:ok, merge_requests} ->
        held = held(host, Derivation.base_lookups(merge_requests))
        {:ok, Derivation.derive(merge_requests, path, held)}

      {:error, reason} when elem(reason, 0) in [:no_credentials, :unauthorized] ->
        {:error, {:no_access, Forge.error_message(reason)}}

      {:error, reason} ->
        {:error, Forge.error_message(reason)}
    end
  end

  # Where a host's API is when it isn't `https://<host>/api/v4`: a GitLab installed under a path, or
  # behind a proxy. `config :shipshit, :api_bases, %{"git.example.com" => "https://example.com/gitlab/api/v4"}`.
  defp api_bases, do: Application.get_env(:shipshit, :api_bases, %{})

  @doc "The API base configured for `host`, if it isn't `https://<host>/api/v4`."
  @spec api_base(String.t()) :: String.t() | nil
  def api_base(host), do: api_bases()[host]

  # A Base Branch whose commits can't be read holds nothing known: the map is still useful, so
  # this logs and carries on.
  defp held(host, lookups) do
    lookups
    |> Task.async_stream(&{{&1.project_id, &1.branch}, Forge.held_merge_requests(host, &1)},
      max_concurrency: @concurrency,
      timeout: :infinity
    )
    |> Enum.reduce(%{}, fn {:ok, {key, result}}, acc ->
      case result do
        {:ok, iids} ->
          Map.put(acc, key, iids)

        {:error, reason} ->
          Logger.warning(
            "can't read the Base Branch #{elem(key, 1)}: #{Forge.error_message(reason)}"
          )

          acc
      end
    end)
  end
end
