defmodule Shipshit.Forge.Credentials do
  @moduledoc """
  Finding the tokens for a GitLab host: the one the user pasted in the app
  (`Shipshit.Forge.TokenStore`), `glab`'s (the OS keyring is never read, so it has none to give
  while it keeps tokens there), `GITLAB_TOKEN` if `host` is the one `GITLAB_HOST` names
  (gitlab.com when unset), as `glab` does, then the token on the `Shipshit.Forge.Host`, else in
  the `[[hosts]]` entry of `config.toml` in the state directory. A token meant for one host
  never goes to another.

  The sources are a map, `%{glab: program, env: variables, config: file}`, so tests use a fake
  `glab` and a controlled environment and never the user's own. A run's are `from_env/0`, which
  `config :shipshit, :credential_sources` overrides.
  """

  alias Shipshit.Forge.Host
  alias Shipshit.Forge.TokenStore

  @token_variables ["GITLAB_TOKEN", "GITLAB_ACCESS_TOKEN", "OAUTH_TOKEN"]

  # How long `glab` may take to give a token, in milliseconds.
  @cli_timeout 10_000

  @type sources :: %{
          glab: Path.t(),
          env: %{optional(String.t()) => String.t()},
          config: Path.t()
        }

  @doc "The `glab` on `PATH`, this process's environment and the config file in the state directory."
  @spec from_env() :: sources()
  def from_env do
    Application.get_env(:shipshit, :credential_sources) ||
      %{
        glab: "glab",
        env: System.get_env(),
        config: Path.join(Shipshit.StateDir.path(), "config.toml")
      }
  end

  @doc """
  Every token `host` can be tried with, in the order to try them, without repeats: the one pasted
  in the app, `glab`'s, `GITLAB_TOKEN`, the one on the host, the one in `config.toml`. A source
  that gives a stale token is no reason to stop at it: the caller tries the next when GitLab
  answers 401. The OS keyring is never read.
  """
  @spec gitlab_tokens(Host.t(), sources()) :: [String.t()]
  def gitlab_tokens(%Host{} = host, sources),
    do: host |> gitlab_sources(sources) |> Enum.map(&elem(&1, 1))

  @typedoc "Where a token came from."
  @type source :: :stored | :glab | :env | :host | :config

  @doc "`gitlab_tokens/2`, each with the source it came from; a token two sources have counts for the first."
  @spec gitlab_sources(Host.t(), sources()) :: [{source(), String.t()}]
  def gitlab_sources(%Host{} = host, sources) do
    # `glab` answers with its environment's token whatever the host: ask for its config only.
    clean = for variable <- @token_variables, do: {variable, nil}
    env_host = bare_host(sources.env["GITLAB_HOST"] || "gitlab.com")

    env_token =
      if String.downcase(env_host) == String.downcase(host.host),
        do: non_empty(sources.env["GITLAB_TOKEN"])

    glab =
      cli_token(sources.glab, ["config", "get", "token", "--host", host.host], sources,
        env: clean
      )

    [
      stored: TokenStore.fetch(host.host),
      glab: glab,
      env: env_token,
      host: non_empty(host.token),
      config: configured(host, sources.config)
    ]
    |> Enum.reject(fn {_source, token} -> is_nil(token) end)
    |> Enum.uniq_by(&elem(&1, 1))
  end

  # `GITLAB_HOST` is taken by `glab` with or without a scheme.
  defp bare_host(value) do
    value |> String.trim() |> String.replace(~r{^[a-z]+://}i, "") |> String.trim_trailing("/")
  end

  # What the program prints, if it succeeds with some output. A missing program is no token,
  # and neither is one that doesn't answer in time (`glab` waiting on a keyring prompt).
  defp cli_token(program, args, sources, options) do
    task = Task.async(fn -> run_cli(program, args, options) end)

    case Task.yield(task, Map.get(sources, :timeout, @cli_timeout)) || Task.shutdown(task) do
      {:ok, token} -> token
      _no_answer -> nil
    end
  end

  defp run_cli(program, args, options) do
    case System.cmd(program, args, options) do
      {output, 0} -> non_empty(output)
      {_output, _failed} -> nil
    end
  rescue
    # No such program, or it can't run.
    ErlangError -> nil
  end

  defp configured(host, file) do
    with {:ok, text} <- File.read(file),
         {:ok, toml} <- TomlElixir.decode(text),
         [_ | _] = hosts <- toml["hosts"],
         %{"token" => token} <-
           Enum.find(hosts, &(String.downcase(&1["host"] || "") == String.downcase(host.host))) do
      non_empty(token)
    else
      _no_entry -> nil
    end
  end

  defp non_empty(nil), do: nil

  defp non_empty(token) do
    case String.trim(token) do
      "" -> nil
      trimmed -> trimmed
    end
  end
end
