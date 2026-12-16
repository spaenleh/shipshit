defmodule Shipshit.Forge.Host do
  @moduledoc """
  A GitLab host the user watches a Group on: its name (`gitlab.example.com`), optionally the
  base of its API (`https://host/api/v4` when absent; tests point it at a local server) and a
  token pasted for it.
  """

  @type t :: %__MODULE__{host: String.t(), api_base: String.t() | nil, token: String.t() | nil}

  @enforce_keys [:host]
  defstruct [:host, :api_base, :token]

  @doc "The base of the REST API v4 of `host`, without a trailing slash."
  @spec api_base(t()) :: String.t()
  def api_base(%__MODULE__{api_base: nil, host: host}), do: "https://#{host}/api/v4"
  def api_base(%__MODULE__{api_base: base}), do: String.trim_trailing(base, "/")
end
