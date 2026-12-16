defmodule ShipshitWeb.MapLiveTest do
  # The page, mounted as the Window does. Rules are pinned at the domain; this checks what shows
  # and what a click does.
  use ShipshitWeb.ConnCase

  alias Shipshit.Fixtures
  alias Shipshit.Forge.Fake
  alias Shipshit.Watching

  defp watch_and_refresh do
    group = Fixtures.invest_group()
    Fake.put_group(group.group, group.merge_requests, group.held)
    {:ok, _} = Watching.watch("git.example.test", group.group)
    {:ok, _} = Watching.refresh_group()
    group
  end

  test "serves the favicon and the logo shown in the header", %{conn: conn} do
    assert conn |> get("/favicon.ico") |> response(200)
    assert conn |> get("/images/logo.png") |> response(200)

    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, ~s|h1 img.brand[src="/images/logo.png"][alt="Shipshit"]|)
  end

  test "asks which group to watch on first run", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")

    assert html =~ "Which group should Shipshit watch?"
    assert has_element?(view, "#group-form")
  end

  test "choosing a group fetches it and shows its map", %{conn: conn} do
    group = Fixtures.invest_group()
    Fake.put_group(group.group, group.merge_requests, group.held)
    {:ok, view, _html} = live(conn, ~p"/")

    view
    |> form("#group-form", group: %{host: "git.example.test", path: group.group})
    |> render_submit()

    html = render_async(view)

    assert html =~ "Open merge requests in team/invest"
    assert html =~ "47 open, 8 of them from Renovate."
    assert has_element?(view, "#canvas .card", "Change backend !34")
  end

  test "says why a refresh failed and keeps the map", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")
    Fake.fail({:http, "git.example.test", "timeout"})

    view |> element("#refresh") |> render_click()
    html = render_async(view)

    assert html =~ "couldn&#39;t reach git.example.test: timeout"
    assert has_element?(view, "#canvas .card")
  end

  test "lists what to merge first, as the prototype did", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")

    rows =
      view
      |> element("#first")
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("tbody tr")

    ids = rows |> LazyHTML.attribute("id")

    assert ids ==
             for(
               [id, _] <- Fixtures.json!("invest_group")["expected"]["merge_first"],
               do: "first-" <> id
             )
  end

  test "a card opens its details with links, and Escape closes them", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")

    view |> render_hook("select", %{"id" => "backend!34"})

    assert has_element?(view, "#drawer h2", "Change backend !34")

    assert has_element?(
             view,
             ~s|#drawer a[href^="https://gitlab.example.test/"]|,
             "Open in GitLab"
           )

    assert has_element?(view, ~s|#drawer a[href^="https://app.clickup.com/t/"]|)

    render_keydown(view, "key", %{"key" => "Escape"})
    refute has_element?(view, "#drawer")
  end

  test "the details list what has to merge first and what waits", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")

    html = view |> render_hook("select", %{"id" => "backend!37"})

    assert html =~ "Has to merge first (2)"
    assert html =~ "Waits for this ("
    assert has_element?(view, ~s|#drawer button[phx-value-id="backend!34"]|)
  end

  test "choosing a person dims the cards that are not theirs", %{conn: conn} do
    group = watch_and_refresh()
    mover = group.expected["nodes"]["backend!34"]["ball"] |> hd()
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element(~s|#people button[phx-value-p="#{mover}"]|) |> render_click()

    assert has_element?(view, ~s|#canvas .card:not(.off)[data-id="backend!34"]|)
    assert has_element?(view, "#canvas .card.off")
  end

  test "the role decides what the person is filtered as", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element(~s|#people button[phx-value-p="user01"]|) |> render_click()

    as_move =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#canvas .card.off")
      |> Enum.count()

    view |> element("#role-form") |> render_change(%{role: "any"})

    as_any =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#canvas .card.off")
      |> Enum.count()

    assert as_any <= as_move
  end

  test "same-ticket links can be hidden", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#canvas path.edge.ticket")
    refute has_element?(view, "#canvas.hide-tickets")

    view |> element("#tickets") |> render_click(%{"value" => "off"})

    assert has_element?(view, "#canvas.hide-tickets")
  end

  test "the stamp says when the data is from and names the host", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#stamp-time")
    assert has_element?(view, "#settings-link", "git.example.test")
  end

  test "whose move lists each person's merge requests", %{conn: conn} do
    group = watch_and_refresh()
    mover = group.expected["nodes"]["backend!34"]["ball"] |> hd()
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, "#move-#{mover} li", "backend !34")
  end

  test "a refresh made elsewhere, as by the CLI, shows without a reload", %{conn: conn} do
    group = watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")
    assert render(view) =~ "47 open"
    Fake.put_group(group.group, Enum.take(group.merge_requests, 2))

    {:ok, _} = Watching.refresh_group()

    assert render(view) =~ "2 open"
  end

  test "the header links to Settings", %{conn: conn} do
    watch_and_refresh()
    {:ok, view, _html} = live(conn, ~p"/")

    assert has_element?(view, ~s|#settings-link[href="/settings"]|)
  end

  describe "when GitLab can't be read" do
    setup do
      Fake.fail({:no_credentials, "git.example.test"})
      {:ok, _} = Watching.watch("git.example.test", "team/invest")
      :ok
    end

    test "says there is no access and links to Settings, where the token is set", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      render_async(view)

      assert has_element?(view, "#no-access", "No access to git.example.test")
      assert has_element?(view, ~s|#no-access a[href="/settings"]|)
      refute has_element?(view, "input[type=password]")
    end

    test "a group chosen but not fetched yet is fetched as the page opens", %{conn: conn} do
      group = Fixtures.invest_group()
      Fake.fail(nil)
      Fake.put_group(group.group, group.merge_requests, group.held)
      {:ok, _} = Watching.watch("git.example.test", group.group)

      {:ok, view, _html} = live(conn, ~p"/")
      render_async(view)

      assert has_element?(view, "#canvas .card")
    end
  end
end
