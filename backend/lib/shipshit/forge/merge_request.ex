defmodule Shipshit.Forge.MergeRequest do
  @moduledoc """
  A Merge Request as the Forge reports it, in Forge-neutral terms: what the derivation needs and
  nothing of GitLab's own shapes. `Shipshit.Derivation` turns a list of these into Dependencies.
  """

  @typedoc "A person: `%{username: String.t(), name: String.t()}`."
  @type person :: %{username: String.t(), name: String.t()}

  @type t :: %__MODULE__{
          project_id: pos_integer(),
          repo: String.t(),
          default_branch: String.t(),
          project_url: String.t(),
          iid: pos_integer(),
          title: String.t(),
          url: String.t(),
          draft: boolean(),
          author: person(),
          assignees: [person()],
          reviewers: [person()],
          approved_by: [person()],
          source_branch: String.t(),
          target_branch: String.t(),
          created_at: String.t(),
          updated_at: String.t(),
          conflicts: boolean(),
          merge_status: String.t() | nil,
          pipeline: String.t() | nil,
          threads_open: boolean(),
          notes: non_neg_integer(),
          description: String.t()
        }

  @enforce_keys [:project_id, :repo, :iid, :author, :source_branch, :target_branch]
  defstruct [
    :project_id,
    :repo,
    :default_branch,
    :project_url,
    :iid,
    :title,
    :url,
    :author,
    :source_branch,
    :target_branch,
    :created_at,
    :updated_at,
    :merge_status,
    :pipeline,
    draft: false,
    assignees: [],
    reviewers: [],
    approved_by: [],
    conflicts: false,
    threads_open: false,
    notes: 0,
    description: ""
  ]
end
