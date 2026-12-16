defmodule Shipshit.Forge do
  @moduledoc """
  The Forge behaviour, and the dispatcher the domain calls.

  A Forge adapter (`Shipshit.Forge.GitLab`) maps its Forge's API to Forge-neutral types
  (`Shipshit.Forge.MergeRequest`), so the domain never sees a GitLab shape. Which adapter serves
  is an application setting (`config :shipshit, :forge`), which tests point at a fake: no test
  reaches a real Forge.

  Every callback blocks on the network and fails with `{:error, reason}`; `error_message/1` words
  a reason for the person who has to act on it.
  """

  alias Shipshit.Derivation.Dependencies
  alias Shipshit.Forge.Host
  alias Shipshit.Forge.MergeRequest

  @typedoc "Why a Forge request failed. The first element of each says which host."
  @type reason ::
          {:no_credentials, host :: String.t()}
          | {:unauthorized, host :: String.t()}
          | {:not_found, what :: String.t()}
          | {:api, host :: String.t(), status :: pos_integer(), message :: String.t()}
          | {:http, host :: String.t(), message :: String.t()}
          | {:unexpected, host :: String.t(), message :: String.t()}

  @doc """
  Every open Merge Request of the group at `group_path` and of its subgroups, with the details
  the derivation needs (pipeline, conflicts, approvals, the project it is in).
  """
  @callback merge_requests(Host.t(), group_path :: String.t()) ::
              {:ok, [MergeRequest.t()]} | {:error, reason()}

  @doc """
  The numbers of the Merge Requests named in the merge commits that `lookup.branch` has and the
  project's default branch has not ("chore: merge !43 ... into the lane 3 base").
  """
  @callback held_merge_requests(Host.t(), Dependencies.base_lookup()) ::
              {:ok, [pos_integer()]} | {:error, reason()}

  @typedoc "Who the credentials, as they resolve now, are GitLab's for, and where they came from."
  @type access :: %{username: String.t(), source: Shipshit.Forge.Credentials.source()}

  @doc "Whether GitLab takes any of the host's tokens, and as which user. Blocks on the network."
  @callback check_access(Host.t()) :: {:ok, access()} | {:error, reason()}

  @doc "Whether GitLab takes any of the host's tokens, and as which user. Blocks on the network."
  @spec check_access(Host.t()) :: {:ok, access()} | {:error, reason()}
  def check_access(host), do: adapter().check_access(host)

  @doc "Every open Merge Request of `group_path`. Blocks on the network."
  @spec merge_requests(Host.t(), String.t()) :: {:ok, [MergeRequest.t()]} | {:error, reason()}
  def merge_requests(host, group_path), do: adapter().merge_requests(host, group_path)

  @doc "What a Base Branch holds. Blocks on the network."
  @spec held_merge_requests(Host.t(), Dependencies.base_lookup()) ::
          {:ok, [pos_integer()]} | {:error, reason()}
  def held_merge_requests(host, lookup), do: adapter().held_merge_requests(host, lookup)

  defp adapter, do: Application.fetch_env!(:shipshit, :forge)

  @doc "A Forge failure, worded for the person who reads it, with what to check."
  @spec error_message(reason()) :: String.t()
  def error_message({:no_credentials, host}) do
    "no credentials for #{host}: save a personal access token for it in Settings, or set " <>
      "GITLAB_TOKEN (with GITLAB_HOST) and restart"
  end

  def error_message({:unauthorized, host}),
    do: "#{host} refused the token; check it is valid and can read the group"

  def error_message({:not_found, what}),
    do: "#{what} doesn't exist, or the token can't see it"

  def error_message({:api, host, status, message}),
    do: "#{host} answered HTTP #{status}: #{message}"

  def error_message({:http, host, message}),
    do: "couldn't reach #{host}: #{message}; check your network connection"

  def error_message({:unexpected, host, message}),
    do: "unexpected answer from #{host}: #{message}"
end
