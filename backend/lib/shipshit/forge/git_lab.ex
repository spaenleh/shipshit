defmodule Shipshit.Forge.GitLab do
  @moduledoc """
  The GitLab adapter, for gitlab.com and self-hosted GitLab: REST v4 for a group's open merge
  requests, their projects, details and approvals. It maps what GitLab answers to
  `Shipshit.Forge.MergeRequest`; nothing of GitLab's shapes leaves this module. It is the fetching
  half of the prototype `mr_graph.py`, which went through `glab api`.
  """

  @behaviour Shipshit.Forge

  alias Shipshit.Forge.Credentials
  alias Shipshit.Forge.Host
  alias Shipshit.Forge.Http
  alias Shipshit.Forge.MergeRequest

  # GitLab's maximum page size.
  @page 100
  # How many requests run at once: GitLab is shared with the rest of the team.
  @concurrency 8

  @impl Shipshit.Forge
  def merge_requests(%Host{} = host, group_path) do
    with {:ok, ctx} <- context(host),
         {:ok, rows} <-
           get_all(ctx, "groups/#{quote_path(group_path)}/merge_requests?state=opened&scope=all"),
         {:ok, projects} <- projects(ctx, rows),
         {:ok, details} <-
           each(ctx, rows, &"projects/#{&1["project_id"]}/merge_requests/#{&1["iid"]}"),
         {:ok, approvals} <-
           each(ctx, rows, &"projects/#{&1["project_id"]}/merge_requests/#{&1["iid"]}/approvals") do
      {:ok,
       [rows, details, approvals]
       |> Enum.zip()
       |> Enum.map(fn {row, detail, approval} ->
         map(row, detail, approval, projects[row["project_id"]])
       end)}
    end
  end

  @impl Shipshit.Forge
  def held_merge_requests(%Host{} = host, %{
        project_id: id,
        default_branch: default,
        branch: branch
      }) do
    with {:ok, ctx} <- context(host),
         {:ok, compare} <-
           get_json(
             ctx,
             "projects/#{id}/repository/compare?from=#{quote_path(default)}&to=#{quote_path(branch)}"
           ) do
      {:ok, held(compare)}
    end
  end

  # The merge commits of the branch, and the merge requests they name.
  defp held(compare) do
    for commit <- compare["commits"] || [],
        Regex.match?(~r/\bmerge\b/i, commit["title"] || ""),
        [number] <- Regex.scan(~r/!(\d+)/, commit["title"], capture: :all_but_first),
        do: String.to_integer(number)
  end

  # The first token GitLab doesn't refuse. A stale one (as `glab`'s config can hold while its
  # real token is in the keyring) is skipped, and the next source is tried.
  defp context(host) do
    api = Host.api_base(host)

    case Credentials.gitlab_sources(host, Credentials.from_env()) do
      [] -> {:error, {:no_credentials, host.host}}
      sources -> accepted(host, api, sources)
    end
  end

  defp accepted(host, api, sources) do
    with {:ok, _source, token, _response} <- first_accepted(host, api, sources),
         do: {:ok, %{host: host, api: api, token: token}}
  end

  defp first_accepted(host, _api, []), do: {:error, {:unauthorized, host.host}}

  defp first_accepted(host, api, [{source, token} | rest]) do
    case Http.get(host, api <> "/user", [{"private-token", token}]) do
      {:ok, %{status: 401}} -> first_accepted(host, api, rest)
      {:ok, response} -> {:ok, source, token, response}
      {:error, _reason} = error -> error
    end
  end

  @impl Shipshit.Forge
  def check_access(%Host{} = host) do
    api = Host.api_base(host)

    case Credentials.gitlab_sources(host, Credentials.from_env()) do
      [] ->
        {:error, {:no_credentials, host.host}}

      sources ->
        with {:ok, source, _token, response} <- first_accepted(host, api, sources),
             {:ok, user} <- Http.decode(host, response) do
          {:ok,
           %{username: user["username"] || user["name"] || "an unnamed user", source: source}}
        end
    end
  end

  defp projects(ctx, rows) do
    ids = rows |> Enum.map(& &1["project_id"]) |> Enum.uniq() |> Enum.sort()

    with {:ok, fetched} <- each(ctx, ids, &"projects/#{&1}") do
      {:ok, ids |> Enum.zip(fetched) |> Map.new()}
    end
  end

  defp map(row, detail, approvals, project) do
    %MergeRequest{
      project_id: row["project_id"],
      repo: project["path"],
      default_branch: project["default_branch"],
      project_url: project["web_url"],
      iid: row["iid"],
      title: row["title"],
      url: row["web_url"],
      draft: row["draft"] == true,
      author: person(row["author"]),
      assignees: Enum.map(row["assignees"] || [], &person/1),
      reviewers: Enum.map(row["reviewers"] || [], &person/1),
      approved_by: Enum.map(approvals["approved_by"] || [], &person(&1["user"])),
      source_branch: row["source_branch"],
      target_branch: row["target_branch"],
      created_at: row["created_at"],
      updated_at: row["updated_at"],
      conflicts: detail["has_conflicts"] == true,
      merge_status: detail["detailed_merge_status"],
      pipeline: get_in(detail, ["head_pipeline", "status"]),
      # GitLab says whether the blocking discussions are resolved; only an explicit false blocks.
      threads_open: detail["blocking_discussions_resolved"] == false,
      notes: row["user_notes_count"] || 0,
      description: row["description"] || ""
    }
  end

  defp person(user), do: %{username: user["username"], name: user["name"]}

  # Every page of a list, a hundred at a time, until one is short.
  defp get_all(ctx, path), do: get_all(ctx, path, 1, [])

  defp get_all(ctx, path, page, acc) do
    separator = if String.contains?(path, "?"), do: "&", else: "?"

    case get_json(ctx, "#{path}#{separator}per_page=#{@page}&page=#{page}") do
      {:ok, rows} when is_list(rows) and length(rows) < @page ->
        {:ok, acc ++ rows}

      {:ok, rows} when is_list(rows) ->
        get_all(ctx, path, page + 1, acc ++ rows)

      {:ok, other} ->
        {:error, {:unexpected, ctx.host.host, "expected a list, got #{inspect(other, limit: 3)}"}}

      error ->
        error
    end
  end

  # One GET per item, a few at a time, in order; the first failure is the answer.
  defp each(ctx, items, path_of) do
    results =
      items
      |> Task.async_stream(&get_json(ctx, path_of.(&1)),
        max_concurrency: @concurrency,
        timeout: :infinity,
        ordered: true
      )
      |> Enum.map(fn {:ok, result} -> result end)

    case Enum.find(results, &match?({:error, _reason}, &1)) do
      nil -> {:ok, Enum.map(results, fn {:ok, json} -> json end)}
      error -> error
    end
  end

  defp get_json(ctx, path) do
    with {:ok, response} <-
           Http.get(ctx.host, ctx.api <> "/" <> path, [{"private-token", ctx.token}]) do
      case Http.decode(ctx.host, response) do
        {:error, {:not_found, _}} ->
          {:error, {:not_found, "GitLab's #{path |> String.split("?") |> hd()}"}}

        other ->
          other
      end
    end
  end

  # A path as one URL segment: `my-team/my-project` is `my-team%2Fmy-project`.
  defp quote_path(path), do: URI.encode(path, &URI.char_unreserved?/1)
end
