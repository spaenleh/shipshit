defmodule Shipshit.Derivation.Dependencies do
  @moduledoc """
  Finds what each open Merge Request waits for, before any reduction.

  "B waits for A" when:

    * `:stack`: B's target branch is A's source branch.
    * `:base`: B targets a branch that has no Merge Request of its own (a throwaway Base Branch
      such as `no-ticket/lane3-base`). The Base Branch waits for every open Merge Request named
      in its merge commits (`:holds`: "chore: merge !43 ... into the lane 3 base").
    * `:needs`: B's description says so (see `Shipshit.Derivation.Descriptions`).

  Pure: the one thing it can't know, which Merge Requests a Base Branch holds, is given as a map.
  """

  alias Shipshit.Derivation.Descriptions
  alias Shipshit.Derivation.Edges
  alias Shipshit.Forge.MergeRequest

  # Renovate's bot accounts: their Merge Requests are dependency updates nobody waits for.
  @bots ["renovatebot", "renovate-bot", "renovate"]

  @typedoc "A Base Branch to ask the Forge about: the branch in the project, and its default branch."
  @type base_lookup :: %{
          project_id: pos_integer(),
          default_branch: String.t(),
          branch: String.t()
        }

  @typedoc "Which Merge Requests (by number) each `{project_id, branch}` Base Branch holds."
  @type held :: %{{pos_integer(), String.t()} => [pos_integer()]}

  @type result :: %{
          merge_requests: [map()],
          base_branches: [map()],
          edges: [Edges.edge()]
        }

  @doc """
  The Base Branches whose merge commits are worth asking the Forge for: every target branch of
  a Merge Request that is not the default branch and is not another Merge Request's source.
  """
  @spec base_lookups([MergeRequest.t()]) :: [base_lookup()]
  def base_lookups(merge_requests) do
    sources = MapSet.new(merge_requests, &{&1.project_id, &1.source_branch})

    merge_requests
    |> Enum.reject(
      &(&1.target_branch == &1.default_branch or
          MapSet.member?(sources, {&1.project_id, &1.target_branch}))
    )
    |> Enum.map(
      &%{project_id: &1.project_id, default_branch: &1.default_branch, branch: &1.target_branch}
    )
    |> Enum.uniq()
  end

  @doc """
  Merge Requests, Base Branches and Dependencies of the group at `group_path`, from what the
  Forge reported. `held` says what each Base Branch holds (`base_lookups/1` names them); one
  missing is taken to hold nothing known.
  """
  @spec build([MergeRequest.t()], String.t(), held()) :: result()
  def build(forge_merge_requests, group_path, held) do
    ctx = context(forge_merge_requests, group_path)
    mrs = Enum.map(forge_merge_requests, &merge_request(&1, ctx))

    {bases, edges} = stacks_and_bases(mrs, ctx, held)
    {mrs, edges} = descriptions(mrs, edges, bases, ctx)

    %{merge_requests: mrs, base_branches: bases, edges: Edges.to_list(edges)}
  end

  # What is looked up by name while deriving.
  defp context(merge_requests, group_path) do
    projects =
      merge_requests
      |> Enum.map(&{&1.project_id, &1})
      |> Map.new()

    prefix = group_path |> String.split("/") |> List.last()
    short = Map.new(projects, fn {id, mr} -> {id, short_name(mr.repo, prefix)} end)
    # Projects are visited by id, so when two share a short name the later one wins, as before.
    by_short =
      projects |> Map.keys() |> Enum.sort() |> Map.new(&{Map.fetch!(short, &1), &1})

    %{
      prefix: prefix,
      short: short,
      by_short: by_short,
      projects: projects,
      patterns: Descriptions.patterns(prefix, Map.keys(by_short))
    }
  end

  defp short_name(path, prefix) do
    project = path |> String.split("/") |> List.last()
    String.replace_prefix(project, prefix <> "-", "")
  end

  defp merge_request(%MergeRequest{} = mr, ctx) do
    ticket =
      Regex.run(~r/CU-([0-9a-z]+)/, mr.title <> " " <> mr.source_branch, capture: :all_but_first)

    %{
      id: "#{ctx.short[mr.project_id]}!#{mr.iid}",
      kind: :mr,
      repo: ctx.short[mr.project_id],
      project_id: mr.project_id,
      iid: mr.iid,
      title: clean_title(mr.title),
      url: mr.url,
      project_url: mr.project_url,
      draft: mr.draft,
      author: mr.author,
      assignees: mr.assignees,
      reviewers: mr.reviewers,
      approved_by: mr.approved_by,
      bot: mr.author.username in @bots,
      source: mr.source_branch,
      target: mr.target_branch,
      to_default: mr.target_branch == mr.default_branch,
      ticket: ticket && hd(ticket),
      created: mr.created_at,
      updated: mr.updated_at,
      conflicts: mr.conflicts,
      merge_status: mr.merge_status,
      pipeline: mr.pipeline,
      threads_open: mr.threads_open,
      notes: mr.notes,
      description: mr.description || "",
      quotes: [],
      mentions: []
    }
  end

  defp clean_title(title) do
    title
    |> then(&Regex.replace(~r/^Draft:\s*/, &1, ""))
    |> then(&Regex.replace(~r/\s*\[(CU-[0-9a-z]+|no-ticket)\]\s*$/, &1, ""))
  end

  defp stacks_and_bases(mrs, ctx, held) do
    known = MapSet.new(mrs, & &1.id)
    by_key = Map.new(mrs, &{{&1.project_id, &1.iid}, &1.id})
    by_branch = Map.new(mrs, &{{&1.project_id, &1.source}, &1.id})

    {bases, _known, edges} =
      mrs
      |> Enum.reject(& &1.to_default)
      |> Enum.reduce({[], known, Edges.new()}, fn mr, {bases, known, edges} ->
        stack_or_base(mr, {bases, known, edges}, %{
          ctx: ctx,
          held: held,
          by_key: by_key,
          by_branch: by_branch
        })
      end)

    {Enum.reverse(bases), edges}
  end

  defp stack_or_base(mr, {bases, known, edges}, lookup) do
    case lookup.by_branch[{mr.project_id, mr.target}] do
      nil ->
        gid = "#{mr.repo}:#{mr.target}"
        {bases, known, edges} = ensure_base(gid, mr, {bases, known, edges}, lookup)
        {bases, known, Edges.add(edges, gid, mr.id, :base, nil, &(&1 in known))}

      parent ->
        {bases, known, Edges.add(edges, parent, mr.id, :stack, nil, &(&1 in known))}
    end
  end

  defp ensure_base(gid, mr, {bases, known, edges}, lookup) do
    if MapSet.member?(known, gid) do
      {bases, known, edges}
    else
      iids = lookup.held |> Map.get({mr.project_id, mr.target}, []) |> Enum.uniq() |> Enum.sort()
      known = MapSet.put(known, gid)

      base = %{
        id: gid,
        kind: :base,
        repo: mr.repo,
        project_id: mr.project_id,
        title: mr.target,
        url: "#{mr.project_url}/-/tree/#{mr.target}",
        held: iids
      }

      edges =
        Enum.reduce(iids, edges, fn iid, edges ->
          Edges.add(edges, lookup.by_key[{mr.project_id, iid}], gid, :holds, nil, &(&1 in known))
        end)

      {[base | bases], known, edges}
    end
  end

  defp descriptions(mrs, edges, bases, ctx) do
    known = MapSet.new(mrs, & &1.id) |> MapSet.union(MapSet.new(bases, & &1.id))
    by_key = Map.new(mrs, &{{&1.project_id, &1.iid}, &1.id})

    {declared_mrs, edges} =
      Enum.map_reduce(mrs, edges, fn mr, edges ->
        declare(mr, edges, %{ctx: ctx, mrs: mrs, by_key: by_key, known: known})
      end)

    {declared_mrs, edges}
  end

  defp declare(mr, edges, lookup) do
    declarations = Descriptions.declarations(mr.description, lookup.ctx.patterns)

    {quotes, declared, edges} =
      Enum.reduce(declarations, {[], MapSet.new(), edges}, fn declaration,
                                                              {quotes, declared, edges} ->
        {quote_text, targets} = declared_targets(declaration, mr, lookup)

        if targets == [] do
          {quotes, declared, edges}
        else
          edges = Enum.reduce(targets, edges, &add_needs(&2, &1, mr, quote_text, lookup))
          {[quote_text | quotes], MapSet.union(declared, MapSet.new(targets)), edges}
        end
      end)

    mentions =
      mr.description
      |> Descriptions.all_references(lookup.ctx.patterns)
      |> Enum.map(&resolve(&1, mr, lookup))
      |> Enum.reject(&(is_nil(&1) or &1 == mr.id or &1 in declared))
      |> Enum.uniq()

    {%{mr | quotes: Enum.reverse(quotes), mentions: mentions} |> Map.delete(:description), edges}
  end

  defp add_needs(edges, target, mr, quote_text, lookup),
    do: Edges.add(edges, target, mr.id, :needs, quote_text, &(&1 in lookup.known))

  # What one declaring sentence names: its quote and the Merge Requests, never the writer's own.
  defp declared_targets({quote_text, references, siblings}, mr, lookup) do
    targets =
      Enum.map(references, &resolve(&1, mr, lookup)) ++
        Enum.flat_map(siblings, &sibling_targets(&1, mr, lookup))

    {quote_text, Enum.reject(targets, &(is_nil(&1) or &1 == mr.id))}
  end

  # The Merge Request a reference names: in the repository it names, else in the writer's own.
  defp resolve({project, repo, iid}, mr, lookup) do
    name =
      cond do
        project != "" -> String.replace_prefix(project, lookup.ctx.prefix <> "-", "")
        repo != "" -> String.downcase(repo)
        true -> mr.repo
      end

    lookup.by_key[{lookup.ctx.by_short[name], iid}]
  end

  # "the backend MR": the Merge Request of the same branch or ticket in that repository.
  defp sibling_targets(short, mr, lookup) do
    other = lookup.ctx.by_short[short]

    for o <- lookup.mrs,
        lookup.ctx.by_short[o.repo] == other,
        o.source == mr.source or (mr.ticket != nil and o.ticket == mr.ticket),
        do: o.id
  end
end
