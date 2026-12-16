defmodule ShipshitWeb.UpdateNoticeTest do
  use ShipshitWeb.ConnCase

  alias Shipshit.Shell
  alias Shipshit.Updates
  alias Shipshit.Watching

  setup do
    :sys.replace_state(Updates, fn _ -> %{offer: nil, dismissed: false} end)
    {:ok, _} = Watching.watch("git.example.test", "team/invest")
    :ok
  end

  test "no notice without a newer Release", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    refute has_element?(view, "#update-notice")
  end

  test "a Release found while the page is open appears, and Dismiss hides it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    :ok = Updates.available("0.2.0")

    assert has_element?(view, "#update-notice", "Shipshit 0.2.0 is available.")
    view |> element("#update-notice button", "Dismiss") |> render_click()
    refute has_element?(view, "#update-notice")
  end

  test "the notice is on the Settings page too", %{conn: conn} do
    :ok = Updates.available("0.2.0")

    {:ok, view, _html} = live(conn, ~p"/settings")

    assert has_element?(view, "#update-notice", "0.2.0")
  end

  test "Update asks the shell, and without one says so", %{conn: conn} do
    :ok = Updates.available("0.2.0")
    {:ok, view, _html} = live(conn, ~p"/")

    view |> element("#update-notice button", "Update") |> render_click()
    assert has_element?(view, "#update-notice", "there is no app shell here")

    :ok = Shell.attach(self())
    on_exit(fn -> :sys.replace_state(Shell, fn _ -> nil end) end)
    view |> element("#update-notice button", "Update") |> render_click()

    assert_receive {:shell_request, %{event: "install"}}
    assert has_element?(view, "#update-notice", "Installing Shipshit 0.2.0")
  end

  test "once installed, Restart asks the shell to restart", %{conn: conn} do
    :ok = Shell.attach(self())
    on_exit(fn -> :sys.replace_state(Shell, fn _ -> nil end) end)
    {:ok, view, _html} = live(conn, ~p"/")

    :ok = Updates.installed("0.2.0")
    view |> element("#update-notice button", "Restart") |> render_click()

    assert_receive {:shell_request, %{event: "restart"}}
  end

  test "a failed install says why on the page", %{conn: conn} do
    :ok = Updates.available("0.2.0")
    {:ok, view, _html} = live(conn, ~p"/")

    :ok = Updates.failed("can't write to the install")

    assert has_element?(view, "#update-notice", "Couldn't install Shipshit 0.2.0.")
    assert has_element?(view, "#update-notice", "can't write to the install")
  end
end
