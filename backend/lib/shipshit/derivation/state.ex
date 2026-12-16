defmodule Shipshit.Derivation.State do
  @moduledoc """
  The state of a Merge Request and whose move it is (the Ball).

  The first rule that fits decides:

    1. a draft is the author's to finish;
    2. conflicts are the author's to resolve;
    3. a failed pipeline is the author's to fix;
    4. open threads are the author's to resolve;
    5. an approved Merge Request that waits for others is nobody's move, and one that waits for
       none is ready: the assignee (else the author) merges it;
    6. one with reviewers is the reviewers' to review;
    7. one without reviewers is the author's to ask a review for; a bot's has no author to ask,
       so it is nobody's, to review and merge.
  """

  @type state :: :draft | :conflict | :ci | :threads | :review | :approved | :ready

  @typedoc "The state, the usernames whose move it is, and what the move is."
  @type t :: %{state: state(), ball: [String.t()], move: String.t()}

  @doc "The state of `mr` given the Merge Requests it `waits_for`."
  @spec of(map(), [String.t()]) :: t()
  def of(%{draft: true} = mr, _waits_for), do: author(mr, :draft, "finish the draft")
  def of(%{conflicts: true} = mr, _waits_for), do: author(mr, :conflict, "resolve the conflicts")
  def of(%{pipeline: "failed"} = mr, _waits_for), do: author(mr, :ci, "fix the pipeline")

  def of(%{threads_open: true} = mr, _waits_for),
    do: author(mr, :threads, "resolve the open threads")

  def of(%{approved_by: [_ | _]} = mr, []) do
    people = if mr.assignees == [], do: [mr.author], else: mr.assignees
    %{state: :ready, ball: usernames(people), move: "merge"}
  end

  def of(%{approved_by: [_ | _]}, _waits_for),
    do: %{state: :approved, ball: [], move: "wait for the MRs before it"}

  def of(%{reviewers: [_ | _] = reviewers}, _waits_for),
    do: %{state: :review, ball: usernames(reviewers), move: "review"}

  def of(%{bot: true}, _waits_for), do: %{state: :review, ball: [], move: "review and merge"}
  def of(mr, _waits_for), do: author(mr, :review, "ask for a review")

  defp author(mr, state, move), do: %{state: state, ball: [mr.author.username], move: move}

  defp usernames(people), do: Enum.map(people, & &1.username)
end
