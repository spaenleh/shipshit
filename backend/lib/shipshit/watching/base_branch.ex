defmodule Shipshit.Watching.BaseBranch do
  @moduledoc """
  A Base Branch: a target branch that no Merge Request has as its source, such as
  `no-ticket/lane3-base`. It combines open Merge Requests so that later work can build on them,
  has no Merge Request of its own and is never merged. It waits for the Merge Requests it holds.
  """

  use Ash.Resource,
    otp_app: :shipshit,
    domain: Shipshit.Watching,
    data_layer: AshSqlite.DataLayer

  @fields [:node_id, :repo, :project_id, :title, :url, :held]

  sqlite do
    table "base_branches"
    repo Shipshit.Repo
  end

  actions do
    defaults [:read, :destroy]

    create :record do
      description "Stores a Base Branch of the snapshot being written."
      accept @fields
    end
  end

  attributes do
    uuid_v7_primary_key :id

    attribute :node_id, :string, allow_nil?: false, public?: true
    attribute :repo, :string, allow_nil?: false, public?: true
    attribute :project_id, :integer, allow_nil?: false, public?: true
    attribute :title, :string, allow_nil?: false, public?: true
    attribute :url, :string, allow_nil?: false, public?: true
    # The numbers of the Merge Requests its merge commits name.
    attribute :held, {:array, :integer}, allow_nil?: false, default: [], public?: true
  end

  @doc "The attributes that store a derived Base Branch node."
  @spec attributes(map()) :: map()
  def attributes(node), do: node |> Map.put(:node_id, node.id) |> Map.take(@fields)

  @doc "The derivation's node for a stored Base Branch."
  @spec to_node(struct()) :: map()
  def to_node(record) do
    record
    |> Map.take(@fields)
    |> Map.put(:id, record.node_id)
    |> Map.delete(:node_id)
    |> Map.put(:kind, :base)
  end
end
