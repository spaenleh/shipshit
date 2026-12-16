defmodule ShipshitWeb.SettingsLive do
  @moduledoc """
  Settings: the watched Group, and for each host the personal access token that lets Shipshit read
  GitLab, with instructions to make one.

  A token is pasted into a form, handed to `Shipshit.Watching.save_token/2` and forgotten: it is
  never kept in the page's assigns, never put in the address and never shown back (only its last
  four characters, and which source the working credentials come from).
  """

  use ShipshitWeb, :live_view

  import ShipshitWeb.MapComponents, only: [brand: 1, group_form: 1]

  alias Shipshit.Watching

  @source_names %{
    stored: "the token saved here",
    glab: "glab's login",
    env: "the GITLAB_TOKEN variable",
    host: "the token on the host entry",
    config: "config.toml"
  }

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Settings",
       error: nil,
       group_error: nil,
       saved: nil,
       results: %{},
       testing: nil
     )
     |> load()}
  end

  defp load(socket) do
    hosts = Watching.token_hosts()

    assign(socket,
      group: Watching.watched_group(),
      statuses: Enum.map(hosts, &Watching.token_status/1)
    )
  end

  @impl Phoenix.LiveView
  def handle_event("watch", %{"group" => %{"host" => host, "path" => path}}, socket) do
    case Watching.watch(host, path) do
      {:ok, _group} ->
        {:noreply,
         socket |> assign(error: nil, group_error: nil, saved: "group", results: %{}) |> load()}

      {:error, error} ->
        {:noreply, assign(socket, group_error: Exception.message(error), saved: nil)}
    end
  end

  def handle_event("save_token", %{"host" => host, "access" => %{"token" => token}}, socket) do
    case Watching.save_token(host, token) do
      :ok -> {:noreply, socket |> assign(error: nil, saved: host) |> clear_result(host) |> load()}
      {:error, message} -> {:noreply, assign(socket, error: message, saved: nil)}
    end
  end

  def handle_event("remove_token", %{"host" => host}, socket) do
    :ok = Watching.remove_token(host)
    {:noreply, socket |> assign(error: nil, saved: nil) |> clear_result(host) |> load()}
  end

  # GitLab is asked in a task: the page stays usable while it answers.
  def handle_event("test_access", %{"host" => host}, socket) do
    {:noreply,
     socket
     |> assign(testing: host)
     |> clear_result(host)
     |> start_async(:test_access, fn -> {host, Watching.test_access(host)} end)}
  end

  @impl Phoenix.LiveView
  def handle_async(:test_access, {:ok, {host, result}}, socket),
    do:
      {:noreply,
       assign(socket, testing: nil, results: Map.put(socket.assigns.results, host, result))}

  def handle_async(:test_access, {:exit, reason}, socket),
    do:
      {:noreply,
       assign(socket, testing: nil, error: "the test stopped unexpectedly: #{inspect(reason)}")}

  defp clear_result(socket, host),
    do: assign(socket, results: Map.delete(socket.assigns.results, host))

  defp safe_id(host), do: String.replace(host, ~r/[^A-Za-z0-9]/, "-")

  defp source_name(source), do: Map.fetch!(@source_names, source)

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <main class="page" id="page">
      <header class="page">
        <div>
          <h1><.brand /> Settings</h1>
          <p class="sub">The group Shipshit watches, and how it signs in to GitLab.</p>
        </div>
        <div class="stamp">
          <.link class="linkbtn" id="back-to-map" navigate={~p"/"}>Back to the map</.link>
        </div>
      </header>

      <section>
        <h2>Group</h2>
        <p class="sub">
          The GitLab group whose open merge requests are mapped. Choosing another forgets the map of the first; it is fetched again when you go back.
        </p>
        <.group_form
          error={@group_error}
          host={(@group && @group.host) || ""}
          path={(@group && @group.path) || ""}
          cancel?={false}
          submit="Save group"
        />
        <p :if={@saved == "group"} class="ok" id="group-saved">
          Group saved. <.link navigate={~p"/"}>Back to the map</.link> to fetch it.
        </p>
      </section>

      <section :for={status <- @statuses} id={"token-#{safe_id(status.host)}"}>
        <h2>GitLab access: {status.host}</h2>
        <p class="sub" id={"token-state-#{safe_id(status.host)}"}>
          <%= cond do %>
            <% status.stored -> %>
              A token ending {status.stored} is saved here.
            <% true -> %>
              No token is saved here.
          <% end %>
          <%= if status.sources == [] do %>
            Shipshit has no token for this host from anywhere, so it can't read it yet.
          <% else %>
            Tried in this order, the first one GitLab takes is used: {Enum.map_join(
              status.sources,
              ", ",
              &source_name/1
            )}.
          <% end %>
        </p>

        <form
          id={"token-form-#{safe_id(status.host)}"}
          class="groupform"
          phx-submit="save_token"
          autocomplete="off"
        >
          <input type="hidden" name="host" value={status.host} />
          <label>
            Personal access token
            <input
              type="password"
              name="access[token]"
              placeholder="glpat-…"
              required
              autocomplete="off"
            />
          </label>
          <button class="chip" type="submit">Save</button>
          <button
            class="chip"
            type="button"
            phx-click="remove_token"
            phx-value-host={status.host}
            disabled={is_nil(status.stored)}
          >
            Remove
          </button>
          <button
            class="chip"
            type="button"
            phx-click="test_access"
            phx-value-host={status.host}
            disabled={@testing == status.host}
          >
            {if @testing == status.host, do: "Testing…", else: "Test access"}
          </button>
          <p :if={@saved == status.host} class="ok" id={"saved-#{safe_id(status.host)}"}>
            Token saved.
          </p>
          <p :if={@error && @saved == nil} class="banner" role="alert">{@error}</p>
        </form>

        <p
          :if={result = @results[status.host]}
          class={["result", match?({:ok, _}, result) && "ok"]}
          id={"result-#{safe_id(status.host)}"}
          role="status"
        >
          <%= case result do %>
            <% {:ok, access} -> %>
              It works: GitLab knows you as {access.username}, using {source_name(access.source)}.
            <% {:error, message} -> %>
              It doesn't work: {message}
          <% end %>
        </p>

        <.instructions host={status.host} />
      </section>

      <section :if={@statuses == []}>
        <h2>GitLab access</h2>
        <p class="sub">Choose a group above first; then its host gets a token field here.</p>
      </section>
    </main>
    """
  end

  attr :host, :string, required: true

  defp instructions(assigns) do
    ~H"""
    <details class="howto" open>
      <summary>How to make a token</summary>
      <ol>
        <li>
          Open
          <a
            href={"https://#{@host}/-/user_settings/personal_access_tokens"}
            target="_blank"
            rel="noopener"
            id={"token-link-#{safe_id(@host)}"}
          >https://{@host}/-/user_settings/personal_access_tokens</a>
          (it opens in your browser; sign in if asked). Or, on <code>https://{@host}</code>, open your avatar menu, then Edit profile, then Access tokens.
        </li>
        <li>Choose Add new token.</li>
        <li>Give it a name, such as <code>shipshit</code>, and an expiry date.</li>
        <li>Tick only the <code>read_api</code> scope. Shipshit only reads.</li>
        <li>Create it, copy the token (GitLab shows it once), and paste it above, then Save.</li>
        <li>Press Test access to check that GitLab takes it.</li>
      </ol>
      <p class="sub">
        Why not just use glab's login? Shipshit never reads the operating system's keyring, and when glab keeps its token there, it has none to give; the one left in its config file is often out of date. The token you save here is kept in a file only you can read, for this host only.
      </p>
    </details>
    """
  end
end
