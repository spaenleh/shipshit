defmodule Shipshit.Forge.TokenStore do
  @moduledoc """
  The personal access token the user pasted in the app for a GitLab host, kept in the state
  directory as `tokens/<host>` (mode 0600, in a directory of mode 0700). It is never logged and
  never shown back in full: `hint/1` gives the last four characters.
  """

  alias Shipshit.StateDir

  # How much of a token may be shown back: enough to tell two apart, not enough to use.
  @hint_length 4

  @doc "Stores `token` for `host`, replacing the earlier one. The file is private before the token is written."
  @spec save(String.t(), String.t()) :: :ok | {:error, String.t()}
  def save(host, token) do
    token = String.trim(token)
    path = path(host)

    cond do
      token == "" ->
        {:error, "the token is empty: paste a personal access token with the read_api scope"}

      String.contains?(token, ["\n", "\r"]) ->
        {:error, "a token is one line: paste just the token"}

      true ->
        write(path, token)
    end
  end

  defp write(path, token) do
    dir = Path.dirname(path)
    File.mkdir_p!(dir)
    File.chmod!(dir, 0o700)
    tmp = path <> ".tmp"
    File.rm(tmp)
    # Erlang can't open a file with a mode, so the empty file is made private first.
    File.write!(tmp, "", [:exclusive])
    File.chmod!(tmp, 0o600)
    File.write!(tmp, token)
    File.rename!(tmp, path)
    :ok
  rescue
    error in File.Error -> {:error, "can't store the token: #{Exception.message(error)}"}
  end

  @doc "The stored token for `host`, or `nil`."
  @spec fetch(String.t()) :: String.t() | nil
  def fetch(host) do
    case File.read(path(host)) do
      {:ok, token} -> if String.trim(token) == "", do: nil, else: String.trim(token)
      {:error, _reason} -> nil
    end
  end

  @doc "Forgets the stored token for `host`."
  @spec delete(String.t()) :: :ok
  def delete(host) do
    File.rm(path(host))
    :ok
  end

  @doc "The hosts a token is stored for (as the file names them: lower case, made safe)."
  @spec hosts() :: [String.t()]
  def hosts do
    case File.ls(Path.join(StateDir.path(), "tokens")) do
      {:ok, names} -> names |> Enum.reject(&String.ends_with?(&1, ".tmp")) |> Enum.sort()
      {:error, _reason} -> []
    end
  end

  @doc "The last characters of the stored token, as `…abcd`, or `nil` when there is none."
  @spec hint(String.t()) :: String.t() | nil
  def hint(host) do
    case fetch(host) do
      nil -> nil
      token -> "…" <> String.slice(token, -@hint_length, @hint_length)
    end
  end

  # One file per host; the host is made safe as a file name.
  defp path(host) do
    safe = host |> String.downcase() |> String.replace(~r/[^a-z0-9.\-]/, "_")
    Path.join([StateDir.path(), "tokens", safe])
  end
end
