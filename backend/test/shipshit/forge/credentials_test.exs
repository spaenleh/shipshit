defmodule Shipshit.Forge.CredentialsTest do
  # Finding the tokens: the one pasted in the app, `glab`'s, the environment, the host's. Tests use
  # a fake `glab` and a controlled environment, never the user's own.
  use ExUnit.Case, async: false

  alias Shipshit.Forge.Credentials
  alias Shipshit.Forge.Host
  alias Shipshit.Forge.TokenStore

  @host %Host{host: "git.example.test"}

  defp sources(tmp, overrides \\ %{}) do
    Map.merge(
      %{glab: "/nonexistent/glab", env: %{}, config: Path.join(tmp, "config.toml")},
      overrides
    )
  end

  defp fake_glab!(tmp, script) do
    path = Path.join(tmp, "glab")
    File.write!(path, "#!/bin/sh\n" <> script <> "\n")
    File.chmod!(path, 0o755)
    path
  end

  setup do
    TokenStore.delete("git.example.test")
    on_exit(fn -> TokenStore.delete("git.example.test") end)
  end

  @tag :tmp_dir
  test "uses what glab prints for the host, asked for that host", %{tmp_dir: tmp} do
    glab =
      fake_glab!(
        tmp,
        ~S|[ "$4" = "--host" ] && [ "$5" = "git.example.test" ] && echo "from-glab"|
      )

    assert Credentials.gitlab_tokens(@host, sources(tmp, %{glab: glab})) == ["from-glab"]
  end

  @tag :tmp_dir
  test "offers GITLAB_TOKEN only when GITLAB_HOST names this host", %{tmp_dir: tmp} do
    env = %{"GITLAB_TOKEN" => "from-env", "GITLAB_HOST" => "https://git.example.test/"}
    other = %{"GITLAB_TOKEN" => "from-env", "GITLAB_HOST" => "gitlab.com"}

    assert Credentials.gitlab_tokens(@host, sources(tmp, %{env: env})) == ["from-env"]
    assert Credentials.gitlab_tokens(@host, sources(tmp, %{env: other})) == []
    assert Credentials.gitlab_tokens(@host, sources(tmp, %{env: %{"GITLAB_TOKEN" => "x"}})) == []
  end

  @tag :tmp_dir
  test "offers every source in order, so a stale first one doesn't hide the next", %{tmp_dir: tmp} do
    glab = fake_glab!(tmp, ~S|echo "stale"|)
    env = %{"GITLAB_TOKEN" => "from-env", "GITLAB_HOST" => "git.example.test"}
    :ok = TokenStore.save("git.example.test", "pasted-in-app")

    tokens = Credentials.gitlab_tokens(@host, sources(tmp, %{glab: glab, env: env}))

    assert tokens == ["pasted-in-app", "stale", "from-env"]
  end

  @tag :tmp_dir
  test "offers a token only once however many sources have it", %{tmp_dir: tmp} do
    glab = fake_glab!(tmp, ~S|echo "same"|)
    env = %{"GITLAB_TOKEN" => "same", "GITLAB_HOST" => "git.example.test"}

    assert Credentials.gitlab_tokens(@host, sources(tmp, %{glab: glab, env: env})) == ["same"]
  end

  @tag :tmp_dir
  test "offers the token on the host", %{tmp_dir: tmp} do
    host = %Host{host: "git.example.test", token: " pasted \n"}

    assert Credentials.gitlab_tokens(host, sources(tmp)) == ["pasted"]
  end

  @tag :tmp_dir
  test "offers the host's entry in config.toml, whatever the case of the host", %{tmp_dir: tmp} do
    File.write!(Path.join(tmp, "config.toml"), """
    [[hosts]]
    host = "gitlab.com"
    token = "not-this-one"

    [[hosts]]
    host = "GIT.example.test"
    token = "from-config"
    """)

    assert Credentials.gitlab_tokens(@host, sources(tmp)) == ["from-config"]
  end

  @tag :tmp_dir
  test "a glab that fails or prints nothing gives no token, and a missing one neither", %{
    tmp_dir: tmp
  } do
    failing = fake_glab!(tmp, "echo nope >&2; exit 1")

    assert Credentials.gitlab_tokens(@host, sources(tmp, %{glab: failing})) == []
    assert Credentials.gitlab_tokens(@host, sources(tmp)) == []
  end

  @tag :tmp_dir
  test "a glab that never answers is given up on", %{tmp_dir: tmp} do
    slow = fake_glab!(tmp, "sleep 30")

    assert Credentials.gitlab_tokens(@host, sources(tmp, %{glab: slow, timeout: 100})) == []
  end

  @tag :tmp_dir
  test "a config file that isn't TOML gives no token instead of failing", %{tmp_dir: tmp} do
    File.write!(Path.join(tmp, "config.toml"), "this is = = not toml")

    assert Credentials.gitlab_tokens(@host, sources(tmp)) == []
  end
end
