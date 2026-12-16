defmodule Shipshit.WatchingTest do
  # The domain's code interface, as the LiveView calls it, over the real database and the fake Forge.
  use Shipshit.DataCase

  alias Shipshit.Fixtures
  alias Shipshit.Forge.Fake
  alias Shipshit.Forge.TokenStore
  alias Shipshit.Watching

  setup do
    group = Fixtures.invest_group()
    Fake.put_group(group.group, group.merge_requests, group.held)
    {:ok, group: group}
  end

  describe "choosing the Group" do
    test "no Group is watched at first, so there is no map" do
      assert Watching.watched_group() == nil
      assert Watching.current_snapshot() == nil
    end

    test "a Group is host and path, tidied of the scheme and the slashes" do
      {:ok, group} = Watching.watch(" https://git.example.test/ ", "/team/invest/")

      assert {group.host, group.path} == {"git.example.test", "team/invest"}
      assert group.refreshed_at == nil
    end

    test "a Group needs a host and a path" do
      assert {:error, error} = Watching.watch("", "team/invest")
      assert Exception.message(error) =~ "attribute host is required"

      assert {:error, error} = Watching.watch("git.example.test", " / ")
      assert Exception.message(error) =~ "attribute path is required"
    end

    test "choosing another Group replaces the first and forgets its map", %{group: group} do
      {:ok, _} = Watching.watch("git.example.test", group.group)
      {:ok, _} = Watching.refresh_group()
      assert %{nodes: [_ | _]} = Watching.current_snapshot()

      {:ok, other} = Watching.watch("git.example.test", "team/other")

      assert Watching.watched_group().path == "team/other"
      assert other.refreshed_at == nil
      assert Watching.current_snapshot().nodes == []
    end
  end

  describe "refreshing" do
    test "stores what the Forge reported and the Dependencies derived from it", %{group: group} do
      {:ok, _} = Watching.watch("git.example.test", group.group)

      assert {:ok, refreshed} = Watching.refresh_group()

      assert refreshed.refreshed_at
      snapshot = Watching.current_snapshot()
      assert Enum.count(snapshot.nodes, &(&1.kind == :mr)) == 47
      assert Enum.count(snapshot.nodes, &(&1.kind == :base)) == 4
      assert length(snapshot.edges) == 43
      assert {:merge_requests, "git.example.test", group.group} in Fake.calls()
    end

    test "stores states and moves the same as the derivation says", %{group: group} do
      {:ok, _} = Watching.watch("git.example.test", group.group)
      {:ok, _} = Watching.refresh_group()

      nodes = Map.new(Watching.current_snapshot().nodes, &{&1.id, &1})

      for {id, %{"state" => state} = expected} <- group.expected["nodes"] do
        assert to_string(nodes[id].state) == state
        assert nodes[id].ball == expected["ball"]
        assert nodes[id].unblocks == expected["unblocks"]
      end
    end

    test "keeps the Dependencies' quotes for what descriptions declared", %{group: group} do
      {:ok, _} = Watching.watch("git.example.test", group.group)
      {:ok, _} = Watching.refresh_group()

      needs = for %{type: :needs} = edge <- Watching.current_snapshot().edges, do: edge

      assert length(needs) == 10
      assert Enum.all?(needs, &is_binary(&1.quote))
    end

    test "a second refresh replaces the snapshot instead of adding to it", %{group: group} do
      {:ok, _} = Watching.watch("git.example.test", group.group)
      {:ok, _} = Watching.refresh_group()
      Fake.put_group(group.group, Enum.take(group.merge_requests, 3))

      {:ok, _} = Watching.refresh_group()

      snapshot = Watching.current_snapshot()
      assert length(Enum.filter(snapshot.nodes, &(&1.kind == :mr))) == 3
    end

    test "a failing Forge leaves the earlier snapshot and says what to do", %{group: group} do
      {:ok, _} = Watching.watch("git.example.test", group.group)
      {:ok, first} = Watching.refresh_group()
      Fake.fail({:unauthorized, "git.example.test"})

      assert {:error, {:no_access, message}} = Watching.refresh_group()

      assert message =~ "git.example.test refused the token"
      assert length(Watching.current_snapshot().edges) == 43
      assert Watching.watched_group().refreshed_at == first.refreshed_at
    end

    test "a group GitLab doesn't know is an error worded for the person" do
      {:ok, _} = Watching.watch("git.example.test", "team/missing")

      assert {:error, message} = Watching.refresh_group()

      assert message =~ "the group team/missing doesn't exist"
    end

    test "a token pasted for the host is saved, never shown back in full, and for that host only" do
      assert :ok = Watching.save_token("git.example.test", "glpat-abcdef1234")
      on_exit(fn -> TokenStore.delete("git.example.test") end)

      assert Watching.token_hint("git.example.test") == "…1234"
      assert Watching.token_hint("other.example.test") == nil
      assert {:error, "the token is empty" <> _} = Watching.save_token("git.example.test", " ")
    end

    test "refreshing with no Group chosen asks for one" do
      assert {:error, "no group is watched yet; choose one first"} = Watching.refresh_group()
    end
  end
end
