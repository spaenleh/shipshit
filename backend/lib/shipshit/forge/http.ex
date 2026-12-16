defmodule Shipshit.Forge.Http do
  @moduledoc """
  The HTTP the GitLab adapter needs, on Erlang's own client (`:httpc`), so no package is added
  for a handful of GETs. Redirects are never followed, so a token is only ever sent to the URL
  the adapter built; https is verified against the system's certificate store.
  """

  alias Shipshit.Forge.Host

  @typedoc "An answer: its status, its headers (names in lower case) and its body."
  @type response :: %{status: pos_integer(), headers: %{String.t() => String.t()}, body: binary()}

  # A group of a hundred Merge Requests is a few hundred small requests; each should be quick.
  @timeout 60_000
  @connect_timeout 15_000

  @user_agent "shipshit/" <> to_string(Mix.Project.config()[:version])

  @doc """
  GETs `url` with `headers`. A request that never got an answer is `{:error, {:http, host,
  message}}`; any status is an answer. Blocks on the network.
  """
  @spec get(Host.t(), String.t(), [{String.t(), String.t()}]) ::
          {:ok, response()} | {:error, Shipshit.Forge.reason()}
  def get(%Host{} = host, url, headers) do
    headers = [{"user-agent", @user_agent}, {"accept", "application/json"} | headers]
    request = {String.to_charlist(url), charlists(headers)}
    options = [timeout: @timeout, connect_timeout: @connect_timeout, autoredirect: false]

    case :httpc.request(:get, request, options ++ tls(url), body_format: :binary) do
      {:ok, {{_version, status, _reason}, response_headers, body}} ->
        {:ok, %{status: status, headers: headers_map(response_headers), body: body}}

      {:error, reason} ->
        {:error, {:http, host.host, inspect(reason)}}
    end
  end

  @doc """
  The JSON of a 2xx `response`, else the reason the status stands for: unauthorized for a 401,
  not found for a 404, else what GitLab said.
  """
  @spec decode(Host.t(), response()) :: {:ok, term()} | {:error, Shipshit.Forge.reason()}
  def decode(%Host{} = host, %{status: status, body: body}) when status in 200..299 do
    case Jason.decode(body) do
      {:ok, json} -> {:ok, json}
      {:error, error} -> {:error, {:unexpected, host.host, Exception.message(error)}}
    end
  end

  def decode(%Host{} = host, %{status: 401}), do: {:error, {:unauthorized, host.host}}
  def decode(%Host{}, %{status: 404}), do: {:error, {:not_found, "that"}}

  def decode(%Host{} = host, %{status: status, body: body}),
    do: {:error, {:api, host.host, status, message(body)}}

  defp message(body) do
    case Jason.decode(body) do
      {:ok, %{"message" => message}} when is_binary(message) -> message
      {:ok, %{"error" => error}} when is_binary(error) -> error
      _plain -> body |> String.slice(0, 200) |> String.trim()
    end
  end

  defp charlists(headers),
    do:
      Enum.map(headers, fn {name, value} ->
        {String.to_charlist(name), String.to_charlist(value)}
      end)

  defp headers_map(headers),
    do:
      Map.new(headers, fn {name, value} ->
        {name |> to_string() |> String.downcase(), to_string(value)}
      end)

  defp tls("https://" <> _ = url) do
    host = url |> URI.parse() |> Map.fetch!(:host) |> String.to_charlist()

    [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        server_name_indication: host,
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ]
    ]
  end

  defp tls(_plain), do: []
end
