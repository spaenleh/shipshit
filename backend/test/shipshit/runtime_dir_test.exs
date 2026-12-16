defmodule Shipshit.RuntimeDirTest do
  use ExUnit.Case, async: true

  alias Shipshit.RuntimeDir

  @linux {:unix, :linux}
  @macos {:unix, :darwin}

  test "SHIPSHIT_RUNTIME_DIR wins" do
    env = %{
      "SHIPSHIT_RUNTIME_DIR" => "/run/mine",
      "SHIPSHIT_STATE_DIR" => "/state",
      "XDG_RUNTIME_DIR" => "/run/user/1"
    }

    assert RuntimeDir.resolve(env, @linux, "/state") == "/run/mine"
  end

  test "overriding only the state directory puts the socket there too" do
    env = %{"SHIPSHIT_STATE_DIR" => "/state", "XDG_RUNTIME_DIR" => "/run/user/1"}

    assert RuntimeDir.resolve(env, @linux, "/state") == "/state"
  end

  test "on Linux it is shipshit under XDG_RUNTIME_DIR" do
    assert RuntimeDir.resolve(
             %{"XDG_RUNTIME_DIR" => "/run/user/1"},
             @linux,
             "/home/u/.local/state/shipshit"
           ) ==
             "/run/user/1/shipshit"
  end

  test "a relative XDG_RUNTIME_DIR is ignored" do
    assert RuntimeDir.resolve(%{"XDG_RUNTIME_DIR" => "run"}, @linux, "/state") == "/state"
  end

  test "macOS has no runtime directory, so the socket is in the state directory" do
    assert RuntimeDir.resolve(%{"XDG_RUNTIME_DIR" => "/run/user/1"}, @macos, "/state") == "/state"
  end

  test "a run with its own state directory (dev, test) keeps its socket there, not in the user's runtime directory" do
    assert RuntimeDir.path() == Shipshit.StateDir.path()
  end

  test "the socket is shipshit.sock inside it" do
    assert RuntimeDir.socket_path("/run/mine") == "/run/mine/shipshit.sock"
  end
end
