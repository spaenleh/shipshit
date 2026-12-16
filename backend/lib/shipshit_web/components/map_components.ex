defmodule ShipshitWeb.MapComponents do
  @moduledoc """
  The pieces of the map page: cards, the table of what to merge first, the canvas of positioned
  cards and SVG arrows, whose move it is, the Merge Requests on their own and the drawer.

  They only draw what `Shipshit.Mapping` computed; a rule belongs there, not here.
  """

  use Phoenix.Component

  alias Shipshit.Mapping.Layout

  @labels %{
    draft: "Draft",
    conflict: "Conflict",
    ci: "Pipeline failed",
    threads: "Open threads",
    review: "In review",
    approved: "Approved, waiting",
    ready: "Ready to merge"
  }

  @doc "The words for a state."
  @spec label(atom()) :: String.t()
  def label(state), do: Map.fetch!(@labels, state)

  @doc "A node as a short link text: `backend !12`, or a Base Branch's name."
  @spec short(map()) :: String.t()
  def short(%{kind: :base, title: title}), do: title
  def short(%{repo: repo, iid: iid}), do: "#{repo} !#{iid}"

  defp bare(%{kind: :base, title: title}), do: title
  defp bare(%{iid: iid}), do: "!#{iid}"

  @doc "The summary line under the title."
  @spec lede([map()]) :: String.t()
  def lede(mrs) do
    bots = Enum.count(mrs, & &1.bot)
    waiting = Enum.count(mrs, &(&1.waits_for != []))
    ready = Enum.count(mrs, &(&1.state == :ready))

    "#{length(mrs)} open, #{bots} of them from Renovate. #{waiting} wait for another open merge request; #{ready} can merge now."
  end

  @doc "Whether the person filter lets `node` show: bases never match a chosen person."
  @spec visible?(map(), String.t() | nil, String.t()) :: boolean()
  def visible?(_node, nil, _role), do: true
  def visible?(%{kind: :base}, _person, _role), do: false

  def visible?(node, person, role) do
    (role in ["ball", "any"] and person in node.ball) or
      (role in ["author", "any"] and node.author.username == person) or
      (role in ["reviewer", "any"] and Enum.any?(node.reviewers, &(&1.username == person)))
  end

  # ---- the group form

  attr :error, :string, default: nil
  attr :host, :string, required: true
  attr :path, :string, required: true
  attr :cancel?, :boolean, required: true

  @doc "The form to choose the Group to watch."
  def group_form(assigns) do
    ~H"""
    <form id="group-form" class="groupform" phx-submit="watch">
      <label>
        Host <input type="text" name="group[host]" value={@host} placeholder="gitlab.com" required />
      </label>
      <label>
        Group path
        <input type="text" name="group[path]" value={@path} placeholder="my-team/my-project" required />
      </label>
      <button class="chip" type="submit">Watch and refresh</button>
      <button :if={@cancel?} class="linkbtn" type="button" phx-click="change_group">Cancel</button>
      <p :if={@error} class="banner" role="alert" id="error">{@error}</p>
    </form>
    """
  end

  attr :host, :string, required: true
  attr :message, :string, required: true
  attr :hint, :string, default: nil
  attr :error, :string, default: nil

  @doc "What to do when GitLab can't be read: paste a personal access token for the host."
  def access_form(assigns) do
    ~H"""
    <form id="access-form" class="groupform" phx-submit="save_token" autocomplete="off">
      <p class="banner" role="alert" id="no-access">No access to {@host}: {@message}</p>
      <label>
        Personal access token for {@host}
        <input
          type="password"
          name="access[token]"
          placeholder="glpat-…"
          required
          autocomplete="off"
        />
      </label>
      <button class="chip" type="submit">Save token and retry</button>
      <span :if={@hint} class="sub" id="token-hint">A token ending {@hint} is saved, and was refused.</span>
      <span class="sub">
        Create one in GitLab under Preferences, Access tokens, with the <code>read_api</code>
        scope. It is kept for this host only, in a file only you can read.
      </span>
      <p :if={@error} class="banner" role="alert" id="error">{@error}</p>
    </form>
    """
  end

  # ---- people

  attr :node, :map, required: true

  defp people(assigns) do
    ~H"""
    <.who person={@node.author} node={@node} />
    <%= if @node.reviewers == [] do %>
      <span>no reviewer</span>
    <% else %>
      <span aria-label="reviewed by">→</span>
      <.who :for={person <- @node.reviewers} person={person} node={@node} />
    <% end %>
    """
  end

  attr :person, :map, required: true
  attr :node, :map, required: true

  defp who(assigns) do
    ~H"""
    <span
      class={[
        "who",
        @person.username in @node.ball && "ball",
        Enum.any?(@node.approved_by, &(&1.username == @person.username)) && "ok"
      ]}
      title={@person.name}
    >
      {@person.username}
    </span>
    """
  end

  # ---- cards

  attr :node, :map, required: true
  attr :with_repo, :boolean, default: false
  attr :off, :boolean, default: false
  attr :selected, :boolean, default: false
  attr :style, :string, default: nil

  @doc "One card: a Merge Request, or a Base Branch."
  def card(%{node: %{kind: :base}} = assigns) do
    ~H"""
    <div
      class={["card", "base", "s-base", @off && "off", @selected && "sel"]}
      data-id={@node.id}
      tabindex="0"
      style={@style}
    >
      <div class="top"><span class="pill">Base branch, never merged</span></div>
      <div class="ttl"><a href={@node.url} target="_blank" rel="noopener">{@node.title}</a></div>
      <div class="ppl">holds {Enum.map_join(@node.held, " ", &"!#{&1}") |> blank("unknown")}</div>
    </div>
    """
  end

  def card(assigns) do
    ~H"""
    <div
      class={["card", "s-#{@node.state}", @off && "off", @selected && "sel"]}
      data-id={@node.id}
      tabindex="0"
      style={@style}
    >
      <div class="top">
        <a class="ref" href={@node.url} target="_blank" rel="noopener">
          {if @with_repo, do: @node.repo <> " "}!{@node.iid}
        </a>
        <span class="pill">{label(@node.state)}</span>
        <span :if={@node.unblocks != []} class="unb" title="Merge requests that wait for this one">
          holds <b>{length(@node.unblocks)}</b>
        </span>
      </div>
      <div class="ttl" title={@node.title}>{@node.title}</div>
      <div class="ppl"><.people node={@node} /></div>
    </div>
    """
  end

  defp blank("", fallback), do: fallback
  defp blank(text, _fallback), do: text

  # ---- merge these first

  attr :map, :map, required: true

  @doc "The table of Merge Requests to merge first."
  def first_table(assigns) do
    assigns =
      assign(
        assigns,
        :max,
        assigns.map.first |> Enum.map(&length(&1.unblocks)) |> Enum.max(fn -> 1 end)
      )

    ~H"""
    <div class="tablewrap">
      <table id="first">
        <thead>
          <tr>
            <th>Merge request</th>
            <th>State</th>
            <th>Next move</th>
            <th>Holds back</th>
            <th></th>
          </tr>
        </thead>
        <tbody>
          <tr :for={n <- @map.first} class={"s-#{n.state}"} id={"first-#{n.id}"}>
            <td>
              <a class="mono" href={n.url} target="_blank" rel="noopener">{short(n)}</a>
              <span class="t">{n.title}</span>
            </td>
            <td><span class="pill">{label(n.state)}</span></td>
            <td>
              <b :if={n.ball != []}>{Enum.join(n.ball, ", ")}</b>{if n.ball != [], do: ": "}{n.move}
            </td>
            <td class="num">
              <span class="bar" style={"width:#{round(70 * length(n.unblocks) / @max)}px"}></span>{length(
                n.unblocks
              )}
              <span class="t">
                directly {Enum.map_join(Map.get(@map.succ, n.id, []), ", ", &bare(@map.nodes[&1.to]))}
              </span>
            </td>
            <td>
              <button class="linkbtn" phx-click="reveal" phx-value-id={n.id}>Show in map</button>
            </td>
          </tr>
          <tr :if={@map.first == []}>
            <td colspan="5" class="empty">Nothing holds anything back.</td>
          </tr>
        </tbody>
      </table>
    </div>
    """
  end

  # ---- the map

  @doc "What the line styles on the map mean."
  def legend(assigns) do
    ~H"""
    <div class="legend">
      <span>
        <svg width="34" height="10">
          <line x1="0" y1="5" x2="26" y2="5" class="edge" style="opacity:1" />
          <polygon points="26,1 34,5 26,9" class="m-stack" />
        </svg>stacked: targets the other's branch
      </span>
      <span>
        <svg width="34" height="10">
          <line x1="0" y1="5" x2="26" y2="5" class="edge needs" />
          <polygon points="26,1 34,5 26,9" class="m-needs" />
        </svg>description says it needs the other
      </span>
      <span>
        <svg width="34" height="10">
          <line x1="0" y1="5" x2="26" y2="5" class="edge holds" style="opacity:1" />
          <polygon points="26,1 34,5 26,9" class="m-holds" />
        </svg>through a throwaway base branch
      </span>
      <span>
        <svg width="34" height="10"><line x1="0" y1="5" x2="34" y2="5" class="edge ticket" /></svg>same ticket, other repository
      </span>
      <span><span class="who ball">name</span> their move</span>
      <span><span class="who ok">name</span> approved</span>
    </div>
    """
  end

  attr :map, :map, required: true
  attr :person, :string, default: nil
  attr :role, :string, required: true
  attr :tickets?, :boolean, required: true
  attr :fit?, :boolean, required: true
  attr :selected, :string, default: nil

  @doc "The canvas: bands, column heads, arrows and positioned cards."
  def map_canvas(%{map: %{layout: %{in_map: []}}} = assigns) do
    ~H"""
    <div class="scroll" id="scroll">
      <p class="empty" style="padding:16px">No open merge request waits for another one.</p>
    </div>
    """
  end

  def map_canvas(assigns) do
    layout = assigns.map.layout
    nodes = Enum.map(layout.in_map, &assigns.map.nodes[&1])

    assigns =
      assign(assigns,
        layout: layout,
        in_map_nodes: nodes,
        traces: Jason.encode!(assigns.map.traces),
        project_urls:
          Map.new(assigns.map.merge_requests, &{&1.repo, &1.project_url})
          |> Map.reject(fn {_k, v} -> is_nil(v) end)
      )

    ~H"""
    <div class="scroll" id="scroll">
      <div
        class={["canvas", !@tickets? && "hide-tickets"]}
        id="canvas"
        phx-hook="MapCanvas"
        data-traces={@traces}
        data-pinned={@selected}
        data-fit={to_string(@fit?)}
        data-width={@layout.width}
        style={"width:#{Layout.fmt(@layout.width)}px;height:#{Layout.fmt(@layout.height)}px"}
      >
        <div
          :for={band <- @layout.bands}
          class="band"
          style={"top:#{Layout.fmt(band.top)}px;height:#{Layout.fmt(band.height)}px"}
        >
          <a href={band_url(@project_urls, band.repo)} target="_blank" rel="noopener">{band_name(
            @project_urls,
            band.repo
          )}</a>
        </div>
        <div :for={col <- @layout.columns} class="colhead" style={"left:#{Layout.fmt(col.x)}px"}>
          <b>{col.index}</b>{col.label}
        </div>
        <svg
          width={@layout.width}
          height={@layout.height}
          viewBox={"0 0 #{Layout.fmt(@layout.width)} #{Layout.fmt(@layout.height)}"}
          role="img"
          aria-label="Which open merge request waits for which"
        >
          <defs>
            <marker
              :for={type <- ~w(stack needs holds base)}
              id={"ar-#{type}"}
              viewBox="0 0 8 8"
              refX="7.5"
              refY="4"
              markerWidth="7"
              markerHeight="7"
              orient="auto"
            >
              <path d="M0 0L8 4L0 8z" class={"m-#{type}"} />
            </marker>
          </defs>
          <path :for={t <- @layout.tickets} class="edge ticket" data-a={t.a} data-b={t.b} d={t.d} />
          <path
            :for={c <- @layout.curves}
            class={"edge #{c.type}"}
            data-a={c.from}
            data-b={c.to}
            marker-end={"url(#ar-#{c.type})"}
            d={c.d}
          />
        </svg>
        <.card
          :for={n <- @in_map_nodes}
          node={n}
          off={!visible?(n, @person, @role)}
          selected={@selected == n.id}
          style={card_style(@layout, n.id)}
        />
      </div>
    </div>
    """
  end

  defp card_style(layout, id) do
    %{x: x, y: y} = layout.positions[id]

    "left:#{Layout.fmt(x)}px;top:#{Layout.fmt(y)}px;width:#{layout.card_w}px;height:#{layout.card_h}px"
  end

  defp band_url(project_urls, repo), do: (project_urls[repo] || "#") <> "/-/merge_requests"

  # The project's own name where known (`shop-backend`), else the short one.
  defp band_name(project_urls, repo) do
    case project_urls[repo] do
      nil -> repo
      url -> url |> String.split("/") |> List.last()
    end
  end

  # ---- whose move

  attr :map, :map, required: true

  @doc "What each person can do now."
  def moves(assigns) do
    ~H"""
    <div class="moves" id="moves">
      <div :for={{username, list} <- @map.moves} class="move" id={"move-#{username}"}>
        <h3>{@map.names[username] || username}<span>{length(list)} to do</span></h3>
        <ul>
          <li :for={n <- list}>
            <a class="mono" href={n.url} target="_blank" rel="noopener">{short(n)}</a>
            <span class="a">{n.move}</span>
            <span :if={n.unblocks != []} class="n">holds {length(n.unblocks)}</span>
          </li>
        </ul>
      </div>
      <p :if={@map.moves == []} class="empty">Nobody has a move.</p>
    </div>
    """
  end

  # ---- on their own

  attr :map, :map, required: true
  attr :person, :string, default: nil
  attr :role, :string, required: true
  attr :selected, :string, default: nil

  @doc "The Merge Requests that are not on the map."
  def alone(assigns) do
    ~H"""
    <div id="alone">
      <div :if={@map.alone.mine != []} class="grid">
        <.card
          :for={n <- @map.alone.mine}
          node={n}
          with_repo
          off={!visible?(n, @person, @role)}
          selected={@selected == n.id}
        />
      </div>
      <h3 :if={@map.alone.bots != []} class="sep">Dependency updates from Renovate</h3>
      <div :if={@map.alone.bots != []} class="grid">
        <.card
          :for={n <- @map.alone.bots}
          node={n}
          with_repo
          off={!visible?(n, @person, @role)}
          selected={@selected == n.id}
        />
      </div>
      <p :if={@map.alone.mine == [] and @map.alone.bots == []} class="empty">
        Every open merge request is part of the map.
      </p>
    </div>
    """
  end

  # ---- the drawer

  attr :map, :map, required: true
  attr :id, :string, required: true
  attr :group, :map, required: true

  @doc "The details of one node."
  def drawer(assigns) do
    node = assigns.map.nodes[assigns.id]
    trace = Map.get(assigns.map.traces, assigns.id, %{up: [], down: [], mates: []})
    layer = assigns.map.layout.layer

    order = fn ids -> Enum.sort_by(ids, &{Map.get(layer, &1, 0), &1}) end

    assigns =
      assign(assigns,
        node: node,
        merge_first: order.(trace.up),
        merge_later: order.(trace.down),
        mates: Map.get(assigns.map.mates, assigns.id, [])
      )

    ~H"""
    <aside id="drawer" aria-label="Merge request details">
      <button class="x" phx-click="close" aria-label="Close details">Close</button>
      <%= if @node.kind == :base do %>
        <div>
          <span class="ref">{@node.repo}</span>
          <h2><a href={@node.url} target="_blank" rel="noopener">{@node.title}</a></h2>
        </div>
        <p class="sub">
          A branch that combines open merge requests so that later work can build on them. It has no merge request and is never merged. What targets it has to be rebased onto the default branch once the merge requests it holds are merged.
        </p>
      <% else %>
        <div>
          <a class="ref" href={@node.url} target="_blank" rel="noopener">{short(@node)}</a>
          <h2>{@node.title}</h2>
        </div>
        <div class={["move-line", "s-#{@node.state}"]}>
          <span class="pill">{label(@node.state)}</span>
          <b :if={@node.ball != []}>{Enum.join(@node.ball, ", ")}</b>{if @node.ball != [], do: ": "}{@node.move}
        </div>
        <div>
          <a href={@node.url} target="_blank" rel="noopener">Open in GitLab</a>
          <span :if={@node.ticket}>
            ·
            <a href={"https://app.clickup.com/t/#{@node.ticket}"} target="_blank" rel="noopener">Ticket CU-{@node.ticket}</a>
          </span>
        </div>
        <dl>
          <dt>Author</dt>
          <dd>{@node.author.name}</dd>
          <dt>Reviewer</dt>
          <dd>{names(@node.reviewers)}</dd>
          <dt>Approved by</dt>
          <dd>{names(@node.approved_by)}</dd>
          <dt>Assignee</dt>
          <dd>{names(@node.assignees)}</dd>
          <dt>Branch</dt>
          <dd class="mono">{@node.source}</dd>
          <dt>Target</dt>
          <dd class="mono">{@node.target}</dd>
          <dt>Pipeline</dt>
          <dd>{@node.pipeline || "none"}</dd>
          <dt>GitLab says</dt>
          <dd>{gitlab_says(@node)}</dd>
          <dt>Updated</dt>
          <dd>
            {ago(@node.updated, @group.refreshed_at)}, opened {ago(@node.created, @group.refreshed_at)}
          </dd>
        </dl>
      <% end %>
      <div>
        <h3>Has to merge first ({count_mrs(@merge_first, @map)})</h3>
        <.node_list :if={@merge_first != []} ids={@merge_first} map={@map} />
        <p :if={@merge_first == []} class="empty">Nothing. It can go as soon as it is approved.</p>
      </div>
      <div>
        <h3>Waits for this ({count_mrs(@merge_later, @map)})</h3>
        <.node_list :if={@merge_later != []} ids={@merge_later} map={@map} />
        <p :if={@merge_later == []} class="empty">Nothing.</p>
      </div>
      <div :if={@mates != []}>
        <h3>Same ticket in another repository</h3>
        <.node_list ids={Enum.map(@mates, & &1.id)} map={@map} />
      </div>
      <div :if={@node.kind == :mr and @node.quotes != []}>
        <h3>What its description says</h3>
        <blockquote :for={quote_text <- @node.quotes}>{quote_text}</blockquote>
      </div>
      <div :if={@node.kind == :mr and @node.mentions != []}>
        <h3>Also mentions</h3>
        <.node_list ids={@node.mentions} map={@map} />
      </div>
    </aside>
    """
  end

  attr :ids, :list, required: true
  attr :map, :map, required: true

  defp node_list(assigns) do
    ~H"""
    <ul>
      <li :for={id <- @ids}>
        <% n = @map.nodes[id] %>
        <button phx-click="reveal" phx-value-id={id}>{short(n)}</button>
        <span class="tt" title={n.title}>{if n.kind == :base, do: "base branch", else: n.title}</span>
        <span :if={n.kind == :mr} class={["pill", "s-#{n.state}"]}>{label(n.state)}</span>
        <span :if={n.kind == :base}></span>
      </li>
    </ul>
    """
  end

  defp names([]), do: "nobody"
  defp names(people), do: Enum.map_join(people, ", ", & &1.name)

  defp count_mrs(ids, map), do: Enum.count(ids, &(map.nodes[&1].kind == :mr))

  defp gitlab_says(node) do
    [
      String.replace(to_string(node.merge_status), "_", " "),
      node.conflicts && "has conflicts",
      node.threads_open && "open threads"
    ]
    |> Enum.filter(& &1)
    |> Enum.join(", ")
  end

  # "3 d ago": how long before the Refresh `iso` was.
  defp ago(nil, _now), do: "unknown"
  defp ago(_iso, nil), do: "unknown"

  defp ago(iso, now) do
    case DateTime.from_iso8601(iso) do
      {:ok, at, _offset} ->
        hours = DateTime.diff(now, at, :second) / 3600

        cond do
          hours < 1 -> "under an hour ago"
          hours < 24 -> "#{round(hours)} h ago"
          true -> "#{round(hours / 24)} d ago"
        end

      _invalid ->
        "unknown"
    end
  end
end
