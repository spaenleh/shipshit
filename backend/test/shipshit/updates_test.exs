defmodule Shipshit.UpdatesTest do
  # The update notice's state, as the shell, the socket and the Window drive it.
  use Shipshit.DataCase

  alias Shipshit.Shell
  alias Shipshit.Socket
  alias Shipshit.SocketClient
  alias Shipshit.Updates

  setup do
    # The notice lives in one process for the whole suite: put it back as a launch finds it.
    :sys.replace_state(Updates, fn _ -> %{offer: nil, dismissed: false} end)
    :ok
  end

  test "there is no notice until the shell finds a newer Release" do
    assert Updates.notice() == nil
  end

  test "a Release the shell found is on offer, without a shell to install it until one attaches" do
    :ok = Updates.available("0.2.0")

    assert %{version: "0.2.0", stage: :available, error: nil, shell?: false} = Updates.notice()
    assert Updates.install() == {:error, :no_shell}
  end

  test "installing asks the attached shell, and the report that it is installed offers a restart" do
    :ok = Shell.attach(self())
    on_exit(fn -> :sys.replace_state(Shell, fn _ -> nil end) end)
    :ok = Updates.available("0.2.0")

    assert :ok = Updates.install()
    assert_receive {:shell_request, %{event: "install"}}
    assert %{stage: :installing} = Updates.notice()

    :ok = Updates.installed("0.2.0")
    assert %{stage: :installed, shell?: true} = Updates.notice()

    assert :ok = Updates.restart()
    assert_receive {:shell_request, %{event: "restart"}}
  end

  test "a failed install says why and offers to try again" do
    :ok = Updates.available("0.2.0")

    :ok = Updates.failed("can't write to /usr/local/bin")

    assert %{stage: :failed, error: "can't write to /usr/local/bin"} = Updates.notice()
  end

  test "a dismissed notice stays hidden, until an install makes it matter again" do
    :ok = Updates.available("0.2.0")
    :ok = Updates.dismiss()
    assert Updates.notice() == nil

    :ok = Updates.available("0.2.0")
    assert Updates.notice() == nil

    :ok = Updates.installed("0.2.0")
    assert %{stage: :installed} = Updates.notice()
  end

  test "an Update installed or installing is not replaced by another offer" do
    :ok = Updates.installed("0.2.0")

    :ok = Updates.available("0.3.0")

    assert %{version: "0.2.0", stage: :installed} = Updates.notice()
  end

  test "nothing to install without an offer" do
    assert Updates.install() == {:error, :nothing_to_install}
  end

  describe "over the socket" do
    setup do
      dir = SocketClient.runtime_dir!()
      start_supervised!({Socket, runtime_dir: dir})
      {:ok, dir: dir}
    end

    test "the shell and `shipshit update` report", %{dir: dir} do
      assert %{"ok" => %{}} =
               SocketClient.call(dir, %{"op" => "update_available", "version" => "0.2.0"})

      assert %{stage: :available} = Updates.notice()

      assert %{"ok" => %{}} =
               SocketClient.call(dir, %{"op" => "update_failed", "message" => "nope"})

      assert %{stage: :failed, error: "nope"} = Updates.notice()

      assert %{"ok" => %{}} =
               SocketClient.call(dir, %{"op" => "update_installed", "version" => "0.2.0"})

      assert %{stage: :installed} = Updates.notice()
    end

    test "a report without its version is refused", %{dir: dir} do
      assert %{"err" => %{"code" => "bad_request"}} =
               SocketClient.call(dir, %{"op" => "update_installed"})
    end
  end
end
