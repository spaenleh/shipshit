defmodule Shipshit.Watching.Dependency do
  @moduledoc """
  A Dependency: one node has to merge before another. Its kind says why (`:stack`, `:base`,
  `:holds` or `:needs`, see `Shipshit.Derivation.Dependencies`), and a `:needs` keeps the sentence
  of the description that declared it. Only the reduced Dependencies are stored, in the order
  the derivation found them, which the map's layout depends on.
  """

  use Ash.Resource,
    otp_app: :shipshit,
    domain: Shipshit.Watching,
    data_layer: AshSqlite.DataLayer

  sqlite do
    table "dependencies"
    repo Shipshit.Repo
  end

  actions do
    defaults [:read, :destroy]

    create :record do
      description "Stores a Dependency of the snapshot being written."
      accept [:from_id, :to_id, :kind, :quote, :position]
    end
  end

  attributes do
    uuid_v7_primary_key :id

    # The node that has to merge first, and the one that waits for it.
    attribute :from_id, :string, allow_nil?: false, public?: true
    attribute :to_id, :string, allow_nil?: false, public?: true

    attribute :kind, :atom,
      constraints: [one_of: [:stack, :base, :holds, :needs]],
      allow_nil?: false,
      public?: true

    # The description's sentence, for a `:needs`.
    attribute :quote, :string, public?: true
    attribute :position, :integer, allow_nil?: false, public?: true
  end

  @doc "The attributes that store `edge` at `position`."
  @spec attributes({map(), non_neg_integer()}) :: map()
  def attributes({edge, position}),
    do: %{
      from_id: edge.from,
      to_id: edge.to,
      kind: edge.type,
      quote: edge.quote,
      position: position
    }

  @doc "The derivation's edge for a stored Dependency."
  @spec to_edge(struct()) :: map()
  def to_edge(record),
    do: %{from: record.from_id, to: record.to_id, type: record.kind, quote: record.quote}
end
