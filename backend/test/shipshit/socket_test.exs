defmodule Shipshit.SocketTest do
  # The CLI's channel, as the Rust client uses it, over a real unix socket, the real domain and
  # the fake Forge.
  use Shipshit.DataCase

  alias Shipshit.Fixtures
  alias Shipshit.Forge.Fake
  alias Shipshit.Socket
  alias Shipshit.SocketClient
  alias Shipshit.Watching

  setup do
    dir = SocketClient.runtime_dir!()
    start_supervised!({Socket, runtime_dir: dir})
    {:ok, dir: dir}
  end

  defp refreshed do
    group = Fixtures.invest_group()
    Fake.put_group(group.group, group.merge_requests, group.held)
    {:ok, _} = Watching.watch("git.example.test", group.group)
    {:ok, _} = Watching.refresh_group()
    group
  end

  test "answers with the protocol version it speaks", %{dir: dir} do
    assert %{"v" => 1} = SocketClient.call(dir, %{"op" => "map"})
  end

  test "refuses another protocol version, naming no op", %{dir: dir} do
    reply = SocketClient.call(dir, %{"v" => 99, "op" => "map"})

    assert %{"err" => %{"code" => "version", "message" => message}} = reply
    assert message =~ "restart shipshit"
  end

  test "refuses what isn't JSON, an unknown op and a request without one", %{dir: dir} do
    {:ok, socket} = SocketClient.connect(dir)
    :ok = :gen_tcp.send(socket, "not json\n")
    {:ok, line} = :gen_tcp.recv(socket, 0, 5_000)
    assert %{"err" => %{"code" => "bad_request"}} = Jason.decode!(line)

    assert %{"err" => %{"code" => "bad_request", "message" => "unknown request `nope`"}} =
             SocketClient.call(dir, %{"op" => "nope"})

    assert %{"err" => %{"code" => "bad_request"}} = SocketClient.call(dir, %{})
  end

  test "reads need a watched group", %{dir: dir} do
    for op <- ["map", "first", "moves"] do
      assert %{"err" => %{"code" => "no_group", "message" => message}} =
               SocketClient.call(dir, %{"op" => op})

      assert message =~ "shipshit watch <host> <group>"
    end
  end

  describe "with a refreshed group" do
    setup do
      {:ok, group: refreshed()}
    end

    test "map is the whole snapshot", %{dir: dir} do
      %{"ok" => map} = SocketClient.call(dir, %{"op" => "map"})

      assert map["group"]["path"] == "team/invest"
      assert map["group"]["refreshed_at"]
      assert length(map["merge_requests"]) == 47
      assert length(map["base_branches"]) == 4
      assert length(map["dependencies"]) == 43
      assert %{"from" => _, "to" => _, "type" => _, "quote" => _} = hd(map["dependencies"])
    end

    test "first lists what to merge first, as the page's table does", %{dir: dir, group: group} do
      %{"ok" => %{"merge_requests" => first}} = SocketClient.call(dir, %{"op" => "first"})

      expected = group.expected["merge_first"]
      assert Enum.map(first, &[&1["id"], length(&1["unblocks"])]) == expected
      assert %{"state" => "ready", "directly_unblocks" => ["backend!37"]} = hd(first)
    end

    test "moves lists each person's merge requests, or one person's", %{dir: dir, group: group} do
      mover = hd(group.expected["nodes"]["backend!34"]["ball"])

      %{"ok" => %{"people" => people}} = SocketClient.call(dir, %{"op" => "moves"})

      %{"ok" => %{"people" => [one]}} =
        SocketClient.call(dir, %{"op" => "moves", "person" => mover})

      assert length(people) > 1
      assert one["username"] == mover
      assert Enum.any?(one["merge_requests"], &(&1["id"] == "backend!34"))
    end

    test "moves for a person with no move is empty, not an error", %{dir: dir} do
      assert %{"ok" => %{"people" => []}} =
               SocketClient.call(dir, %{"op" => "moves", "person" => "nobody"})
    end

    test "mr shows what has to merge first, what waits, and what the description said", %{
      dir: dir
    } do
      %{"ok" => mr} = SocketClient.call(dir, %{"op" => "mr", "id" => "backend!37"})

      assert mr["id"] == "backend!37"
      assert Enum.map(mr["has_to_merge_first"], & &1["id"]) == ["backend!34", "backend!36"]
      assert "backend!51" in Enum.map(mr["waits_for_this"], & &1["id"])
      assert Enum.any?(mr["quotes"], &(&1 =~ "Stacked on !36"))

      %{"ok" => with_quote} = SocketClient.call(dir, %{"op" => "mr", "id" => "frontend!34"})
      assert [quote_text | _] = with_quote["quotes"]
      assert is_binary(quote_text)
    end

    test "mr shows a base branch too, and says when an id is unknown", %{dir: dir} do
      %{"ok" => base} =
        SocketClient.call(dir, %{"op" => "mr", "id" => "backend:no-ticket/lane3-base"})

      assert base["kind"] == "base"
      assert 43 in base["held"]

      assert %{"err" => %{"code" => "not_found", "message" => message}} =
               SocketClient.call(dir, %{"op" => "mr", "id" => "backend!999"})

      assert message =~ "backend!999"
      assert %{"err" => %{"code" => "bad_request"}} = SocketClient.call(dir, %{"op" => "mr"})
    end

    test "refresh fetches again and reports when", %{dir: dir, group: group} do
      Fake.put_group(group.group, Enum.take(group.merge_requests, 2))

      assert %{"ok" => %{"path" => "team/invest", "refreshed_at" => at}} =
               SocketClient.call(dir, %{"op" => "refresh"})

      assert at
      %{"ok" => %{"merge_requests" => mrs}} = SocketClient.call(dir, %{"op" => "map"})
      assert length(mrs) == 2
    end

    test "refresh says when GitLab refuses the token, with its own code", %{dir: dir} do
      Fake.fail({:unauthorized, "git.example.test"})

      assert %{"err" => %{"code" => "no_access", "message" => message}} =
               SocketClient.call(dir, %{"op" => "refresh"})

      assert message =~ "refused the token"
    end
  end

  test "watch chooses the group and forgets the earlier map", %{dir: dir} do
    refreshed()

    assert %{
             "ok" => %{
               "host" => "git.example.test",
               "path" => "team/other",
               "refreshed_at" => nil
             }
           } =
             SocketClient.call(dir, %{
               "op" => "watch",
               "host" => "https://git.example.test/",
               "path" => "team/other"
             })

    assert %{"ok" => %{"merge_requests" => []}} = SocketClient.call(dir, %{"op" => "map"})

    assert %{"err" => %{"code" => "bad_request"}} =
             SocketClient.call(dir, %{"op" => "watch", "host" => "x"})
  end

  test "refresh with no group is a no_group error", %{dir: dir} do
    assert %{"err" => %{"code" => "no_group"}} = SocketClient.call(dir, %{"op" => "refresh"})
  end

  test "a second socket on the same runtime directory refuses to start while the first answers",
       %{dir: dir} do
    Process.flag(:trap_exit, true)

    assert {:error,
            {:shutdown,
             {:failed_to_start_child, Shipshit.Socket.Listener, {:already_running, _path}}}} =
             Supervisor.start_link([{Shipshit.Socket.Listener, runtime_dir: dir, name: :second}],
               strategy: :one_for_one
             )
  end

  test "an attached shell is raised on `show`, and only one shell attaches", %{dir: dir} do
    {:ok, shell} = SocketClient.connect(dir)
    SocketClient.send_line(shell, %{"v" => 1, "op" => "shell"})
    {:ok, line} = :gen_tcp.recv(shell, 0, 5_000)
    assert %{"ok" => %{}} = Jason.decode!(line)

    assert %{"ok" => %{}} = SocketClient.call(dir, %{"op" => "show", "activation_token" => "t0k"})
    {:ok, line} = :gen_tcp.recv(shell, 0, 5_000)
    assert %{"event" => "show", "activation_token" => "t0k"} = Jason.decode!(line)

    assert %{"err" => %{"code" => "busy"}} = SocketClient.call(dir, %{"op" => "shell"})
  end

  test "show with no shell attached still answers", %{dir: dir} do
    assert %{"ok" => %{}} = SocketClient.call(dir, %{"op" => "show"})
  end
end
