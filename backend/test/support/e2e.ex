defmodule Shipshit.E2E do
  @moduledoc """
  What the end-to-end tests need: the real `shipshit` binary, built by cargo, and for the
  launched app the backend's release, built by `mix release`.

  `SHIPSHIT_BIN` and `SHIPSHIT_RELEASE` name ones that are built already (CI builds them once);
  without them the helpers build them, which takes a while the first time.
  """

  @doc "The `shipshit` binary: `SHIPSHIT_BIN`, else a debug build of this checkout's."
  @spec binary!() :: Path.t()
  def binary! do
    once(:binary, fn ->
      case System.get_env("SHIPSHIT_BIN") do
        nil -> build_binary!()
        path -> (File.regular?(path) && path) || raise "SHIPSHIT_BIN=#{path} is not a file"
      end
    end)
  end

  # Resolved once per run: every `cli/2` call asks for the binary, and a build each time waits on
  # cargo's lock. The first caller builds and tests running in parallel wait for it.
  defp once(key, resolve) do
    key = {__MODULE__, key}

    :global.trans({key, self()}, fn ->
      case :persistent_term.get(key, nil) do
        nil -> tap(resolve.(), &:persistent_term.put(key, &1))
        resolved -> resolved
      end
    end)
  end

  defp build_binary! do
    root = Path.expand("..", File.cwd!())

    {out, status} =
      System.cmd("cargo", ["build", "--quiet", "-p", "shipshit"],
        cd: root,
        stderr_to_stdout: true
      )

    if status != 0, do: raise("can't build the shipshit binary:\n#{out}")

    Path.join([
      System.get_env("CARGO_TARGET_DIR") || Path.join(root, "target"),
      "debug",
      "shipshit"
    ])
  end

  @doc "The backend's release directory: `SHIPSHIT_RELEASE`, else a `mix release` of this checkout's."
  @spec release!() :: Path.t()
  def release! do
    once(:release, fn ->
      case System.get_env("SHIPSHIT_RELEASE") do
        nil ->
          build_release!()

        dir ->
          (File.regular?(Path.join(dir, "bin/shipshit")) && dir) ||
            raise "SHIPSHIT_RELEASE=#{dir} has no bin/shipshit"
      end
    end)
  end

  defp build_release! do
    dir = Path.join(File.cwd!(), "_build/e2e_release")

    {out, status} =
      System.cmd("mix", ["release", "--overwrite", "--path", dir],
        env: [{"MIX_ENV", "prod"}],
        stderr_to_stdout: true
      )

    if status != 0, do: raise("can't build the backend's release:\n#{out}")
    dir
  end

  @doc """
  Runs `shipshit args`, as an agent would, and returns `{stdout_and_stderr, exit_status}`. `env`
  is added to the environment: tests name their own state and runtime directories, so the user's
  are never touched.
  """
  @spec cli([String.t()], [{String.t(), String.t()}]) :: {String.t(), non_neg_integer()}
  def cli(args, env), do: System.cmd(binary!(), args, env: env, stderr_to_stdout: true)

  @doc "Like `cli/2`, with stderr apart from stdout: `{stdout, stderr, status}`."
  @spec cli_split([String.t()], [{String.t(), String.t()}]) ::
          {String.t(), String.t(), non_neg_integer()}
  def cli_split(args, env) do
    dir = System.tmp_dir!()
    err = Path.join(dir, "shipshit-e2e-#{System.unique_integer([:positive])}.err")

    {out, status} =
      System.cmd("sh", ["-c", ~s(exec "$0" "$@" 2>"$SHIPSHIT_E2E_ERR"), binary!() | args],
        env: [{"SHIPSHIT_E2E_ERR", err} | env]
      )

    stderr = File.read!(err)
    File.rm(err)
    {out, stderr, status}
  end
end
