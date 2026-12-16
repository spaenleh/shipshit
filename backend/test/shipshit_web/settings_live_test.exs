defmodule ShipshitWeb.SettingsLiveTest do
  use ShipshitWeb.ConnCase

  alias Shipshit.Forge.Fake
  alias Shipshit.Forge.TokenStore
  alias Shipshit.Watching

  @host "git.example.test"

  setup do
    TokenStore.delete(@host)
    on_exit(fn -> TokenStore.delete(@host) end)
    {:ok, _} = Watching.watch(@host, "team/invest")
    :ok
  end

  test "shows the watched group and a way back to the map", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/settings")

    assert html =~ "Settings"
    assert has_element?(view, ~s|#group-form input[name="group[path]"][value="team/invest"]|)
    assert has_element?(view, ~s|#back-to-map[href="/"]|)
  end

  test "changing the group forgets the map and says it was saved", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/settings")

    view |> form("#group-form", group: %{host: @host, path: "team/other"}) |> render_submit()

    assert has_element?(view, "#group-saved")
    assert Watching.watched_group().path == "team/other"
  end

  test "a group without a path is refused with the reason", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/settings")

    view |> form("#group-form", group: %{host: @host, path: ""}) |> render_submit()

    assert has_element?(view, "#error", "path")
    assert Watching.watched_group().path == "team/invest"
  end

  describe "the token" do
    test "says none is stored, and a token saved is stored, masked and never echoed", %{
      conn: conn
    } do
      {:ok, view, html} = live(conn, ~p"/settings")
      assert html =~ "No token is saved here."

      html =
        view
        |> form("#token-form-git-example-test", access: %{token: "glpat-secret-ab12"})
        |> render_submit()

      refute html =~ "glpat-secret"
      assert has_element?(view, "#saved-git-example-test")

      assert has_element?(
               view,
               "#token-state-git-example-test",
               "A token ending …ab12 is saved here."
             )

      assert TokenStore.fetch(@host) == "glpat-secret-ab12"
      refute render(view) =~ "glpat-secret"
    end

    test "a token can be removed", %{conn: conn} do
      :ok = Watching.save_token(@host, "glpat-secret-ab12")
      {:ok, view, _html} = live(conn, ~p"/settings")

      view
      |> element(~s|button[phx-click=remove_token][phx-value-host="#{@host}"]|)
      |> render_click()

      assert TokenStore.fetch(@host) == nil
      assert has_element?(view, "#token-state-git-example-test", "No token is saved here.")
    end

    test "an empty paste is refused and nothing is stored", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/settings")

      html =
        view |> form("#token-form-git-example-test", access: %{token: "   "}) |> render_submit()

      assert html =~ "the token is empty"
      assert TokenStore.fetch(@host) == nil
    end

    test "lists the sources that have a token, in the order they are tried", %{conn: conn} do
      :ok = Watching.save_token(@host, "glpat-secret-ab12")
      {:ok, _view, html} = live(conn, ~p"/settings")

      assert html =~ "Tried in this order"
      assert html =~ "the token saved here"
    end

    test "tests access and says who GitLab thinks you are, and from which source", %{conn: conn} do
      Fake.put_access("ann", :stored)
      {:ok, view, _html} = live(conn, ~p"/settings")

      view
      |> element(~s|button[phx-click=test_access][phx-value-host="#{@host}"]|)
      |> render_click()

      render_async(view)

      assert has_element?(view, "#result-git-example-test", "It works: GitLab knows you as ann")
      assert has_element?(view, "#result-git-example-test", "the token saved here")
    end

    test "says why access doesn't work when it doesn't", %{conn: conn} do
      Fake.fail({:unauthorized, @host})
      {:ok, view, _html} = live(conn, ~p"/settings")

      view
      |> element(~s|button[phx-click=test_access][phx-value-host="#{@host}"]|)
      |> render_click()

      render_async(view)

      assert has_element?(
               view,
               "#result-git-example-test",
               "It doesn't work: git.example.test refused the token"
             )
    end

    test "says when the host can't be reached", %{conn: conn} do
      Fake.fail({:http, @host, "econnrefused"})
      {:ok, view, _html} = live(conn, ~p"/settings")

      view
      |> element(~s|button[phx-click=test_access][phx-value-host="#{@host}"]|)
      |> render_click()

      render_async(view)

      assert has_element?(view, "#result-git-example-test", "couldn't reach git.example.test")
    end
  end

  test "has instructions for someone who never made a token, with a link built from the host", %{
    conn: conn
  } do
    {:ok, view, html} = live(conn, ~p"/settings")

    assert html =~ "read_api"
    assert html =~ "Access tokens"
    assert html =~ "glab"

    assert has_element?(
             view,
             ~s|#token-link-git-example-test[href="https://git.example.test/-/user_settings/personal_access_tokens"][target=_blank]|
           )
  end

  test "a token stored for another host gets its own section, where it can be removed", %{
    conn: conn
  } do
    :ok = Watching.save_token("other.example.test", "glpat-other-0001")
    on_exit(fn -> TokenStore.delete("other.example.test") end)

    {:ok, view, _html} = live(conn, ~p"/settings")

    assert has_element?(view, "#token-other-example-test")
  end
end
