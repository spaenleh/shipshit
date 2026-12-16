defmodule Shipshit.Forge.GitLabTest do
  # The GitLab adapter's HTTP and mapping, against a local server that answers with fixtures
  # in GitLab's own shape, and never a real GitLab.
  use ExUnit.Case, async: false

  alias Shipshit.Fixtures
  alias Shipshit.Forge.GitLab
  alias Shipshit.Forge.Host
  alias Shipshit.Forge.MergeRequest
  alias Shipshit.MockForgeServer, as: Mock

  @group "/groups/team%2Finvest/merge_requests"

  setup do
    server = Mock.start!()
    host = %Host{host: "gitlab.example.test", api_base: server.url, token: "pasted"}

    {:ok, server: server, host: host}
  end

  defp gitlab(name), do: Fixtures.json!("gitlab/" <> name)

  defp serve_group(server) do
    Mock.route(server, "GET", @group, {200, [], gitlab("group_merge_requests")})
    Mock.route(server, "GET", "/projects/7", {200, [], gitlab("project_backend")})
    Mock.route(server, "GET", "/projects/8", {200, [], gitlab("project_frontend")})
    Mock.route(server, "GET", "/projects/7/merge_requests/34", {200, [], gitlab("detail_34")})
    Mock.route(server, "GET", "/projects/7/merge_requests/37", {200, [], gitlab("detail_37")})
    Mock.route(server, "GET", "/projects/8/merge_requests/5", {200, [], gitlab("detail_5")})

    Mock.route(
      server,
      "GET",
      "/projects/7/merge_requests/34/approvals",
      {200, [], gitlab("approvals_34")}
    )

    Mock.route(
      server,
      "GET",
      "/projects/7/merge_requests/37/approvals",
      {200, [], %{"approved_by" => []}}
    )

    Mock.route(
      server,
      "GET",
      "/projects/8/merge_requests/5/approvals",
      {200, [], %{"approved_by" => []}}
    )
  end

  describe "a group's open merge requests" do
    test "maps each one with its project, details and approvals", %{server: server, host: host} do
      serve_group(server)

      assert {:ok, [mr34, mr37, fe5]} = GitLab.merge_requests(host, "team/invest")

      assert %MergeRequest{
               project_id: 7,
               repo: "shop-backend",
               default_branch: "develop",
               project_url: "https://gitlab.example.test/team/invest/shop-backend",
               iid: 34,
               title: "Bond issue administration [CU-9zq4dnfzmti]",
               source_branch: "feature/CU-9zq4dnfzmti-bond-issue-administration",
               target_branch: "develop",
               draft: false,
               author: %{username: "ann", name: "Ann Author"},
               reviewers: [%{username: "rae", name: "Rae Reviewer"}],
               approved_by: [%{username: "rae", name: "Rae Reviewer"}],
               pipeline: "success",
               conflicts: false,
               threads_open: false,
               merge_status: "mergeable",
               notes: 3
             } = mr34

      assert mr37.conflicts
      assert mr37.threads_open
      assert mr37.pipeline == nil
      assert mr37.draft
      assert fe5.repo == "shop-frontend"
      assert fe5.description =~ "Needs backend !34"
    end

    test "sends the token in the private-token header and asks for opened merge requests", %{
      server: server,
      host: host
    } do
      serve_group(server)

      {:ok, _} = GitLab.merge_requests(host, "team/invest")

      first = Enum.find(Mock.requests(server), &(&1.path == @group))
      assert first.headers["private-token"] == "pasted"
      assert first.query =~ "state=opened"
      assert first.query =~ "scope=all"
      assert first.query =~ "per_page=100&page=1"
    end

    test "reads every page until one is short", %{server: server, host: host} do
      full = for i <- 1..100, do: %{"iid" => i, "project_id" => 7}

      Mock.route(server, "GET", @group, fn %{query: query} ->
        if query =~ "&page=1", do: {200, [], full}, else: {200, [], []}
      end)

      # The details are not the point here: every one fails, after both pages were asked for.
      {:error, _} = GitLab.merge_requests(host, "team/invest")

      pages = for %{path: @group, query: query} <- Mock.requests(server), do: query
      assert Enum.any?(pages, &(&1 =~ "page=2"))
    end

    test "says the token was refused on a 401", %{server: server, host: host} do
      Mock.route(server, "GET", @group, {401, [], %{"message" => "401 Unauthorized"}})

      assert {:error, {:unauthorized, "gitlab.example.test"}} =
               GitLab.merge_requests(host, "team/invest")
    end

    test "says a group is missing on a 404", %{host: host} do
      assert {:error, {:not_found, what}} = GitLab.merge_requests(host, "team/invest")
      assert what =~ "groups/team%2Finvest/merge_requests"
    end

    test "carries GitLab's own message for another status", %{server: server, host: host} do
      Mock.route(server, "GET", @group, {500, [], %{"message" => "boom"}})

      assert {:error, {:api, "gitlab.example.test", 500, "boom"}} =
               GitLab.merge_requests(host, "team/invest")
    end

    test "reports a host that can't be reached" do
      host = %Host{host: "gitlab.example.test", api_base: "http://127.0.0.1:1", token: "pasted"}

      assert {:error, {:http, "gitlab.example.test", _message}} =
               GitLab.merge_requests(host, "team/invest")
    end

    test "has no credentials to offer without a token", %{server: server} do
      host = %Host{host: "gitlab.example.test", api_base: server.url}

      assert {:error, {:no_credentials, "gitlab.example.test"}} =
               GitLab.merge_requests(host, "team/invest")
    end
  end

  describe "which token is used" do
    # `/user` is the cheap request that tells whether GitLab takes a token.
    defp accept_only(server, good) do
      Mock.route(server, "GET", "/user", fn request ->
        if request.headers["private-token"] == good,
          do: {200, [], %{"id" => 1}},
          else: {401, [], %{"message" => "401"}}
      end)
    end

    @tag :tmp_dir
    test "skips a refused token and uses the next source", %{server: server, tmp_dir: tmp} do
      serve_group(server)
      accept_only(server, "good")
      glab = Path.join(tmp, "glab")
      File.write!(glab, "#!/bin/sh\necho stale\n")
      File.chmod!(glab, 0o755)
      host = %Host{host: "gitlab.example.test", api_base: server.url, token: "good"}
      sources = Application.fetch_env!(:shipshit, :credential_sources)
      Application.put_env(:shipshit, :credential_sources, %{sources | glab: glab})
      on_exit(fn -> Application.put_env(:shipshit, :credential_sources, sources) end)

      assert {:ok, [_, _, _]} = GitLab.merge_requests(host, "team/invest")

      keys =
        for %{path: @group, headers: headers} <- Mock.requests(server),
            do: headers["private-token"]

      assert keys == ["good"]
    end

    test "says the token was refused when every source is", %{server: server, host: host} do
      accept_only(server, "none-of-them")

      assert {:error, {:unauthorized, "gitlab.example.test"}} =
               GitLab.merge_requests(host, "team/invest")
    end
  end

  describe "what a Base Branch holds" do
    test "is the merge requests named in its merge commits, not in the others", %{
      server: server,
      host: host
    } do
      Mock.route(
        server,
        "GET",
        "/projects/7/repository/compare",
        {200, [], gitlab("compare_lane3")}
      )

      lookup = %{project_id: 7, default_branch: "develop", branch: "no-ticket/lane3-base"}

      assert {:ok, [43, 42, 40, 41]} = GitLab.held_merge_requests(host, lookup)

      [request] = Enum.filter(Mock.requests(server), &(&1.path =~ "compare"))
      assert request.query == "from=develop&to=no-ticket%2Flane3-base"
    end

    test "an answer without commits holds nothing", %{server: server, host: host} do
      Mock.route(server, "GET", "/projects/7/repository/compare", {200, [], %{}})
      lookup = %{project_id: 7, default_branch: "develop", branch: "no-ticket/x"}

      assert {:ok, []} = GitLab.held_merge_requests(host, lookup)
    end
  end
end
