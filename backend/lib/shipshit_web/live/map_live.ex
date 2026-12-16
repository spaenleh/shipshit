defmodule ShipshitWeb.MapLive do
  @moduledoc """
  The Window's one page: the dependency map of the watched Group's open Merge Requests.

  It shows what to merge first, the map (columns are merge order, bands are repositories), whose
  move it is and the Merge Requests on their own, with a drawer for one Merge Request, a person
  and role filter, and a Refresh button. It asks `Shipshit.Watching` for the snapshot and for the
  Refresh, and draws what `Shipshit.Mapping` makes of it: no rule is decided here.
  """

  use ShipshitWeb, :live_view

  import ShipshitWeb.MapComponents

  alias Shipshit.Mapping
  alias Shipshit.Watching

  @roles ~w(ball author reviewer any)

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Shipshit",
       person: nil,
       role: "ball",
       tickets?: true,
       fit?: false,
       selected: nil,
       refreshing?: false,
       changing?: false,
       no_access: nil,
       error: nil
     )
     |> load()}
  end

  defp load(socket) do
    snapshot = Watching.current_snapshot()
    map = snapshot && Mapping.build(snapshot)

    selected =
      if map && Map.has_key?(map.nodes, socket.assigns.selected), do: socket.assigns.selected

    assign(socket, group: snapshot && snapshot.group, map: map, selected: selected)
  end

  @impl Phoenix.LiveView
  def handle_event("watch", %{"group" => %{"host" => host, "path" => path}}, socket) do
    case Watching.watch(host, path) do
      {:ok, _group} ->
        {:noreply,
         socket |> assign(changing?: false, error: nil, selected: nil) |> load() |> refresh()}

      {:error, error} ->
        {:noreply, assign(socket, error: Exception.message(error))}
    end
  end

  def handle_event("save_token", %{"access" => %{"token" => token}}, socket) do
    case Watching.save_token(socket.assigns.group.host, token) do
      :ok -> {:noreply, socket |> assign(no_access: nil, error: nil) |> refresh()}
      {:error, message} -> {:noreply, assign(socket, error: message)}
    end
  end

  def handle_event("change_group", _params, socket),
    do: {:noreply, assign(socket, changing?: !socket.assigns.changing?)}

  def handle_event("refresh", _params, socket), do: {:noreply, refresh(socket)}

  def handle_event("person", %{"p" => person}, socket),
    do: {:noreply, assign(socket, person: if(person == "", do: nil, else: person))}

  def handle_event("filter", %{"role" => role}, socket) when role in @roles,
    do: {:noreply, assign(socket, role: role)}

  def handle_event("tickets", params, socket),
    do: {:noreply, assign(socket, tickets?: params["value"] == "on")}

  def handle_event("fit", _params, socket),
    do: {:noreply, assign(socket, fit?: !socket.assigns.fit?)}

  def handle_event("select", %{"id" => id}, socket) do
    selected = if socket.assigns.selected == id, do: nil, else: id
    {:noreply, assign(socket, selected: known(socket, selected))}
  end

  def handle_event("close", _params, socket), do: {:noreply, assign(socket, selected: nil)}

  def handle_event("reveal", %{"id" => id}, socket) do
    {:noreply, socket |> assign(selected: known(socket, id)) |> push_event("reveal", %{id: id})}
  end

  def handle_event("key", %{"key" => "Escape"}, socket),
    do: {:noreply, assign(socket, selected: nil)}

  def handle_event("key", _params, socket), do: {:noreply, socket}

  # The Refresh blocks on the network, so it runs apart from the page, which stays usable.
  defp refresh(%{assigns: %{refreshing?: true}} = socket), do: socket

  defp refresh(socket) do
    socket
    |> assign(refreshing?: true, error: nil, no_access: nil)
    |> start_async(:refresh, &Watching.refresh_group/0)
  end

  @impl Phoenix.LiveView
  def handle_async(:refresh, {:ok, {:ok, _group}}, socket),
    do: {:noreply, socket |> assign(refreshing?: false) |> load()}

  def handle_async(:refresh, {:ok, {:error, {:no_access, message}}}, socket),
    do: {:noreply, assign(socket, refreshing?: false, no_access: message)}

  def handle_async(:refresh, {:ok, {:error, message}}, socket),
    do: {:noreply, assign(socket, refreshing?: false, error: message)}

  def handle_async(:refresh, {:exit, reason}, socket),
    do:
      {:noreply,
       assign(socket,
         refreshing?: false,
         error: "the refresh stopped unexpectedly: #{inspect(reason)}"
       )}

  defp known(%{assigns: %{map: %{nodes: nodes}}}, id), do: if(Map.has_key?(nodes, id), do: id)
  defp known(_socket, _id), do: nil

  @impl Phoenix.LiveView
  def render(%{group: nil} = assigns) do
    ~H"""
    <main class="page" id="page">
      <header class="page">
        <div>
          <h1>Which group should Shipshit watch?</h1>
          <p class="sub">
            Shipshit draws the open merge requests of a GitLab group as a map of what has to merge before what.
            Give the host and the path of the group; it reads GitLab with the login of your own <code>glab</code>, or with <code>GITLAB_TOKEN</code>.
          </p>
        </div>
      </header>
      <.group_form error={@error} host="" path="" cancel?={false} />
    </main>
    """
  end

  def render(assigns) do
    ~H"""
    <main
      class="page"
      id="page"
      phx-hook="MapPage"
      phx-window-keydown="key"
      data-pinned={@selected}
    >
      <header class="page">
        <div>
          <h1>Open merge requests in {@group.path}</h1>
          <p class="sub">{lede(@map.merge_requests)}</p>
        </div>
        <div class="stamp">
          <%= if @group.refreshed_at do %>
            Data from
            <time
              id="stamp-time"
              phx-hook="LocalTime"
              datetime={DateTime.to_iso8601(@group.refreshed_at)}
            >
              {Calendar.strftime(@group.refreshed_at, "%Y-%m-%d %H:%M UTC")}
            </time>
          <% else %>
            Not refreshed yet
          <% end %>
          <br />
          <button class="chip" id="refresh" phx-click="refresh" disabled={@refreshing?}>
            {if @refreshing?, do: "Refreshing…", else: "Refresh"}
          </button>
          <button class="linkbtn" id="change-group" phx-click="change_group">
            {@group.host}: change group
          </button>
        </div>
      </header>

      <.group_form
        :if={@changing?}
        error={@error}
        host={@group.host}
        path={@group.path}
        cancel?={true}
      />
      <p :if={@error && !@changing? && !@no_access} class="banner" role="alert" id="error">
        {@error}
      </p>
      <.access_form
        :if={@no_access}
        host={@group.host}
        message={@no_access}
        hint={Watching.token_hint(@group.host)}
        error={@error}
      />

      <div class="controls">
        <div class="group" id="people">
          <span>Person</span>
          <button
            class="chip"
            phx-click="person"
            phx-value-p=""
            aria-pressed={to_string(@person == nil)}
          >
            Everyone
          </button>
          <button
            :for={username <- @map.people}
            class="chip"
            phx-click="person"
            phx-value-p={username}
            aria-pressed={to_string(@person == username)}
          >
            {username}
          </button>
        </div>
        <form class="group" id="role-form" phx-change="filter">
          <span>as</span>
          <select id="role" name="role" aria-label="Role of the chosen person">
            <option value="ball" selected={@role == "ball"}>whose move it is</option>
            <option value="author" selected={@role == "author"}>author</option>
            <option value="reviewer" selected={@role == "reviewer"}>reviewer</option>
            <option value="any" selected={@role == "any"}>any of these</option>
          </select>
        </form>
        <label class="check">
          <input type="checkbox" id="tickets" checked={@tickets?} phx-click="tickets" value="on" />
          Same-ticket links
        </label>
        <div class="group">
          <button class="chip" id="fit" phx-click="fit" aria-pressed={to_string(@fit?)}>Fit map to width</button>
        </div>
      </div>

      <section>
        <h2>Merge these first</h2>
        <p class="sub">
          Merge requests that wait for nothing and hold others back, by how many they hold back.
        </p>
        <.first_table map={@map} />
      </section>

      <section>
        <h2>What waits for what</h2>
        <figure>
          <.legend />
          <.map_canvas
            map={@map}
            person={@person}
            role={@role}
            tickets?={@tickets?}
            fit?={@fit?}
            selected={@selected}
          />
          <figcaption>
            Arrows point from the merge request that has to merge first to the one that waits for it. Columns are merge order: nothing in a column can merge before everything it points back to. Hover a card to trace its chain; click it for details.
          </figcaption>
        </figure>
      </section>

      <section>
        <h2>Whose move</h2>
        <p class="sub">
          What each person can do now, with the merge requests that free the most others first.
        </p>
        <.moves map={@map} />
      </section>

      <section>
        <h2>On their own</h2>
        <p class="sub">Merge requests that neither wait for another one nor hold one back.</p>
        <.alone map={@map} person={@person} role={@role} selected={@selected} />
      </section>

      <.drawer :if={@selected} map={@map} id={@selected} group={@group} />
    </main>
    """
  end
end
