defmodule ShipshitWeb.UpdateNotice do
  @moduledoc """
  The Window's update notice (ADR 0003): a newer Release on offer, with Update, then Restart.

  It is an `on_mount` hook of the Window's pages, so the notice follows `Shipshit.Updates`
  without a reload and each page needs nothing of its own. The hook handles the notice's events
  and halts the `"update"` broadcast, which a page's own catch-all would take for a change to
  what it shows.
  """

  use ShipshitWeb, :html

  import Phoenix.LiveView

  alias Phoenix.LiveView.Socket
  alias Shipshit.Updates

  @doc "Mounts the notice's state and hooks on a page of the Window."
  @spec on_mount(:default, map(), map(), Socket.t()) :: {:cont, Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    if connected?(socket), do: ShipshitWeb.Endpoint.subscribe(Updates.topic())

    {:cont,
     socket
     |> assign(:update_notice, Updates.notice())
     |> assign(:update_error, nil)
     |> attach_hook(:update_info, :handle_info, &info/2)
     |> attach_hook(:update_event, :handle_event, &event/3)}
  end

  defp info(%Phoenix.Socket.Broadcast{topic: "update"}, socket),
    do: {:halt, assign(socket, :update_notice, Updates.notice())}

  defp info(_message, socket), do: {:cont, socket}

  defp event("install_update", _params, socket), do: {:halt, ask(socket, &Updates.install/0)}
  defp event("restart_update", _params, socket), do: {:halt, ask(socket, &Updates.restart/0)}

  defp event("dismiss_update", _params, socket) do
    :ok = Updates.dismiss()
    {:halt, socket}
  end

  defp event(_event, _params, socket), do: {:cont, socket}

  defp ask(socket, action) do
    case action.() do
      :ok ->
        assign(socket, :update_error, nil)

      {:error, :no_shell} ->
        assign(
          socket,
          :update_error,
          "there is no app shell here to do that; start shipshit from its app and try again"
        )

      {:error, :nothing_to_install} ->
        assign(socket, :update_error, nil)
    end
  end

  @doc "The notice, above the page."
  attr :notice, :map, default: nil
  attr :error, :string, default: nil

  @spec notice(map()) :: Phoenix.LiveView.Rendered.t()
  def notice(assigns) do
    ~H"""
    <div :if={@notice} id="update-notice" role="status" class="update-notice">
      <div class="what">
        <span class="headline">{headline(@notice)}</span>
        <span :if={@notice.error} class="detail">{@notice.error}</span>
        <span :if={@error} class="detail">{@error}</span>
        <span :if={@notice.stage == :installed and not @notice.shell?} class="detail">
          Quit and restart Shipshit to use it.
        </span>
      </div>
      <div class="actions">
        <button
          :if={@notice.stage in [:available, :failed]}
          type="button"
          class="chip"
          phx-click="install_update"
        >
          Update
        </button>
        <button
          :if={@notice.stage == :installed and @notice.shell?}
          type="button"
          class="chip"
          phx-click="restart_update"
        >
          Restart
        </button>
        <button type="button" class="linkbtn" phx-click="dismiss_update">Dismiss</button>
      </div>
    </div>
    """
  end

  defp headline(%{stage: :available, version: version}), do: "Shipshit #{version} is available."
  defp headline(%{stage: :installing, version: version}), do: "Installing Shipshit #{version}..."
  defp headline(%{stage: :installed, version: version}), do: "Shipshit #{version} is installed."
  defp headline(%{stage: :failed, version: version}), do: "Couldn't install Shipshit #{version}."
end
