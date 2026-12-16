defmodule Shipshit.Forge.TokenStoreTest do
  use ExUnit.Case, async: false

  alias Shipshit.Forge.TokenStore

  @host "git.example.test"

  setup do
    TokenStore.delete(@host)
    on_exit(fn -> TokenStore.delete(@host) end)
  end

  defp file, do: Path.join([Shipshit.StateDir.path(), "tokens", @host])

  test "a saved token is found again for that host only" do
    :ok = TokenStore.save(@host, "  glpat-abcdef1234 \n")

    assert TokenStore.fetch(@host) == "glpat-abcdef1234"
    assert TokenStore.fetch("other.example.test") == nil
  end

  test "the file is private to the user, and so is its directory" do
    :ok = TokenStore.save(@host, "glpat-abcdef1234")

    assert File.stat!(file()).mode |> Bitwise.band(0o777) == 0o600
    assert File.stat!(Path.dirname(file())).mode |> Bitwise.band(0o777) == 0o700
  end

  test "only the last four characters are ever shown back" do
    :ok = TokenStore.save(@host, "glpat-abcdef1234")

    assert TokenStore.hint(@host) == "…1234"
    assert TokenStore.hint("other.example.test") == nil
  end

  test "saving again replaces the token" do
    :ok = TokenStore.save(@host, "first-token")
    :ok = TokenStore.save(@host, "second-token")

    assert TokenStore.fetch(@host) == "second-token"
  end

  test "an empty or multi-line paste is refused, and stores nothing" do
    assert {:error, "the token is empty" <> _} = TokenStore.save(@host, "  \n")
    assert {:error, "a token is one line" <> _} = TokenStore.save(@host, "one\ntwo")
    assert TokenStore.fetch(@host) == nil
  end

  test "a host can't make the file name leave the tokens directory" do
    :ok = TokenStore.save("../../evil", "glpat-abcdef1234")

    assert TokenStore.fetch("../../evil") == "glpat-abcdef1234"
    refute File.exists?(Path.join(Shipshit.StateDir.path(), "evil"))
    TokenStore.delete("../../evil")
  end
end
