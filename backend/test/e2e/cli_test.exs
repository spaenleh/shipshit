defmodule Shipshit.E2E.CliTest do
  # The real `shipshit` binary against the backend, over the socket: what an agent sees, byte for
  # byte, and the CLI launching the app it needs.
  use Shipshit.DataCase

  alias Shipshit.E2E
  alias Shipshit.Fixtures
  alias Shipshit.Forge.Fake
  alias Shipshit.Socket
  alias Shipshit.SocketClient
  alias Shipshit.Watching

  @moduletag :e2e
  @moduletag timeout: 600_000

  defp env(dir),
    do: [{"SHIPSHIT_STATE_DIR", dir}, {"SHIPSHIT_RUNTIME_DIR", dir}, {"SHIPSHIT_NO_LAUNCH", "1"}]

  describe "against the backend served in this VM" do
    setup do
      dir = SocketClient.runtime_dir!()
      start_supervised!({Socket, runtime_dir: dir})
      {:ok, dir: dir}
    end

    defp watch_and_refresh do
      group = Fixtures.invest_group()
      Fake.put_group(group.group, group.merge_requests, group.held)
      {:ok, _} = Watching.watch("git.example.test", group.group)
      {:ok, _} = Watching.refresh_group()
      group
    end

    test "with no group watched, every read fails with what to run, and prints nothing", %{
      dir: dir
    } do
      assert {"", err, 1} = E2E.cli_split(["first"], env(dir))

      assert err ==
               "shipshit: no group is watched yet; run `shipshit watch <host> <group>` first\n"
    end

    test "first prints the merge-first list the page shows, as text and as JSON", %{dir: dir} do
      group = watch_and_refresh()

      {text, 0} = E2E.cli(["first"], env(dir))
      {json, 0} = E2E.cli(["first", "--json"], env(dir))

      ids = for [id, _] <- group.expected["merge_first"], do: id
      assert text =~ "Merge these first in team/invest on git.example.test (data from "

      assert text
             |> String.split("\n")
             |> Enum.flat_map(&(Regex.run(~r/^([a-z]+!\d+) /, &1, capture: :all_but_first) || [])) ==
               ids

      assert json |> Jason.decode!() |> get_in(["merge_requests"]) |> Enum.map(& &1["id"]) == ids
    end

    test "show explains what blocks a merge request and what it blocks", %{dir: dir} do
      watch_and_refresh()

      {text, 0} = E2E.cli(["show", "backend!37"], env(dir))

      assert text =~ "backend!37  Change backend !37"
      assert text =~ "Has to merge first (2):"
      assert text =~ "backend!34"
      assert text =~ "What its description says:"
      assert text =~ "\"Stacked on !36"
    end

    test "show of an unknown id fails on stderr", %{dir: dir} do
      watch_and_refresh()

      assert {"", err, 1} = E2E.cli_split(["show", "backend!999"], env(dir))
      assert err =~ "no merge request or base branch backend!999"
    end

    test "moves for one person lists only theirs", %{dir: dir} do
      group = watch_and_refresh()
      mover = hd(group.expected["nodes"]["backend!34"]["ball"])

      {text, 0} = E2E.cli(["moves", "--person", mover], env(dir))

      assert text =~ "#{mover} ("
      assert text =~ "backend!34"
      refute text =~ "\nuser0#{if mover == "user01", do: 2, else: 1} ("
    end

    test "map lists every merge request and the 43 dependencies", %{dir: dir} do
      watch_and_refresh()

      {text, 0} = E2E.cli(["map"], env(dir))

      assert text =~ "Dependencies (43):"
      assert text =~ "backend!34 -> backend!37  (needs)"
      assert text =~ "Base branches (never merged)"
    end

    test "watch chooses a group and refreshes it", %{dir: dir} do
      group = Fixtures.invest_group()
      Fake.put_group(group.group, group.merge_requests, group.held)

      {text, 0} = E2E.cli(["watch", "git.example.test", group.group], env(dir))

      assert text =~ "Watching team/invest on git.example.test (data from "
      assert Watching.watched_group().refreshed_at
    end

    test "refresh says where to set a token when GitLab refuses", %{dir: dir} do
      watch_and_refresh()
      Fake.fail({:unauthorized, "git.example.test"})

      assert {"", err, 1} = E2E.cli_split(["refresh"], env(dir))

      assert err =~
               "git.example.test refused the token; check it is valid and can read the group; open Settings"
    end
  end

  describe "launching the app" do
    @describetag :tmp_dir

    # The state and the socket live in a short directory of their own; the launched app is the
    # real release, run headless, and ended through the pid its state lock holds.
    test "a CLI call starts a headless backend, which keeps serving the next call", %{tmp_dir: _} do
      dir = SocketClient.runtime_dir!()

      env = [
        {"SHIPSHIT_STATE_DIR", dir},
        {"SHIPSHIT_RUNTIME_DIR", dir},
        {"SHIPSHIT_HEADLESS", "1"},
        {"SHIPSHIT_BACKEND", E2E.release!()}
      ]

      on_exit(fn -> stop_app(dir) end)

      assert {"", first, 1} = E2E.cli_split(["map"], env)

      assert first ==
               "shipshit: no group is watched yet; run `shipshit watch <host> <group>` first\n"

      assert File.exists?(Path.join(dir, "shipshit.sock"))

      {watched, 0} = E2E.cli(["watch", "git.example.test", "team/invest", "--no-refresh"], env)
      assert watched =~ "not refreshed yet"

      {map, 0} = E2E.cli(["map"], env)
      assert map =~ "Dependencies (0):"
    end
  end

  defp stop_app(dir) do
    with {:ok, pid} <- File.read(Path.join(dir, "shipshit.lock")) do
      System.cmd("kill", [String.trim(pid)])
    end
  end
end
