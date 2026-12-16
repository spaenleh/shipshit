defmodule Shipshit.Watching.Group do
  @moduledoc """
  The Group being watched: a GitLab host and the path of a group on it (`my-team/my-project`), and when
  it was last refreshed. There is only ever one; choosing another replaces it and forgets the
  snapshot of the old one.
  """

  use Ash.Resource,
    otp_app: :shipshit,
    domain: Shipshit.Watching,
    data_layer: AshSqlite.DataLayer,
    notifiers: [Ash.Notifier.PubSub]

  alias Shipshit.Watching.Changes.ForgetSnapshot
  alias Shipshit.Watching.Changes.ReplaceSnapshot
  alias Shipshit.Watching.Changes.TidyGroup

  sqlite do
    table "groups"
    repo Shipshit.Repo
  end

  actions do
    defaults [:read]

    create :watch do
      description "Chooses the Group to watch, replacing the earlier choice and its snapshot."
      accept [:host, :path]
      upsert? true
      upsert_fields [:host, :path, :refreshed_at]

      change TidyGroup
      change set_attribute(:refreshed_at, nil)
      change ForgetSnapshot
    end

    update :refresh do
      description "Fetches the Group from GitLab and replaces the stored snapshot all at once."
      require_atomic? false

      change ReplaceSnapshot
    end
  end

  pub_sub do
    module ShipshitWeb.Endpoint
    prefix "group"
    # Every open Window follows a change made elsewhere (the CLI's `refresh` or `watch`).
    publish_all :create, [], event: "changed"
    publish_all :update, [], event: "changed"
  end

  attributes do
    # The only row there is.
    attribute :id, :string,
      primary_key?: true,
      allow_nil?: false,
      default: "watched",
      writable?: false

    attribute :host, :string, allow_nil?: false, public?: true
    attribute :path, :string, allow_nil?: false, public?: true
    attribute :refreshed_at, :utc_datetime, public?: true
  end
end
