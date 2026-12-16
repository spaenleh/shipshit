defmodule Shipshit.Watching.MergeRequest do
  @moduledoc """
  An open Merge Request of the watched Group, as of the last Refresh: who wrote and reviews it,
  where it merges, how it stands on GitLab, and the sentences of its description that declare
  what it waits for. What it unblocks and whose move it is are derived when read, not stored.
  """

  use Ash.Resource,
    otp_app: :shipshit,
    domain: Shipshit.Watching,
    data_layer: AshSqlite.DataLayer

  @fields [
    :node_id,
    :repo,
    :project_id,
    :iid,
    :title,
    :url,
    :project_url,
    :draft,
    :author,
    :assignees,
    :reviewers,
    :approved_by,
    :bot,
    :source,
    :target,
    :to_default,
    :ticket,
    :created,
    :updated,
    :conflicts,
    :merge_status,
    :pipeline,
    :threads_open,
    :notes,
    :quotes,
    :mentions
  ]

  sqlite do
    table "merge_requests"
    repo Shipshit.Repo
  end

  actions do
    defaults [:read, :destroy]

    create :record do
      description "Stores a Merge Request of the snapshot being written."
      accept @fields
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :node_id, :string, allow_nil?: false, public?: true
    attribute :repo, :string, allow_nil?: false, public?: true
    attribute :project_id, :integer, allow_nil?: false, public?: true
    attribute :iid, :integer, allow_nil?: false, public?: true
    attribute :title, :string, allow_nil?: false, public?: true
    attribute :url, :string, allow_nil?: false, public?: true
    attribute :project_url, :string, public?: true
    attribute :draft, :boolean, allow_nil?: false, default: false, public?: true
    attribute :author, :map, allow_nil?: false, public?: true
    attribute :assignees, {:array, :map}, allow_nil?: false, default: [], public?: true
    attribute :reviewers, {:array, :map}, allow_nil?: false, default: [], public?: true
    attribute :approved_by, {:array, :map}, allow_nil?: false, default: [], public?: true
    attribute :bot, :boolean, allow_nil?: false, default: false, public?: true
    attribute :source, :string, allow_nil?: false, public?: true
    attribute :target, :string, allow_nil?: false, public?: true
    attribute :to_default, :boolean, allow_nil?: false, default: false, public?: true
    attribute :ticket, :string, public?: true
    # ISO 8601 as GitLab sent them: only ever shown as "N days ago".
    attribute :created, :string, public?: true
    attribute :updated, :string, public?: true
    attribute :conflicts, :boolean, allow_nil?: false, default: false, public?: true
    attribute :merge_status, :string, public?: true
    attribute :pipeline, :string, public?: true
    attribute :threads_open, :boolean, allow_nil?: false, default: false, public?: true
    attribute :notes, :integer, allow_nil?: false, default: 0, public?: true
    attribute :quotes, {:array, :string}, allow_nil?: false, default: [], public?: true
    attribute :mentions, {:array, :string}, allow_nil?: false, default: [], public?: true
  end

  @doc "The attributes that store a derived Merge Request node (`:id` is stored as `:node_id`)."
  @spec attributes(map()) :: map()
  def attributes(node), do: node |> Map.put(:node_id, node.id) |> Map.take(@fields)

  @doc "The derivation's node for a stored Merge Request (people with atom keys, kind `:mr`)."
  @spec to_node(struct()) :: map()
  def to_node(record) do
    record
    |> Map.take(@fields)
    |> Map.put(:id, record.node_id)
    |> Map.delete(:node_id)
    |> Map.put(:kind, :mr)
    |> Map.update!(:author, &Shipshit.Watching.People.atomize/1)
    |> Map.update!(:assignees, &Enum.map(&1, fn p -> Shipshit.Watching.People.atomize(p) end))
    |> Map.update!(:reviewers, &Enum.map(&1, fn p -> Shipshit.Watching.People.atomize(p) end))
    |> Map.update!(:approved_by, &Enum.map(&1, fn p -> Shipshit.Watching.People.atomize(p) end))
  end
end
