defmodule Shipshit.DerivationRulesTest do
  # The rules one by one, on small groups, where the invest group's test pins them all at once.
  use ExUnit.Case, async: true

  alias Shipshit.Derivation
  alias Shipshit.Derivation.Descriptions
  alias Shipshit.Derivation.Reduction
  alias Shipshit.Derivation.State
  alias Shipshit.Forge.MergeRequest

  @ann %{username: "ann", name: "Ann"}
  @rae %{username: "rae", name: "Rae"}

  defp mr(repo, iid, attrs \\ []) do
    base = %MergeRequest{
      project_id: if(repo == "backend", do: 1, else: 2),
      repo: "invest-" <> repo,
      default_branch: "develop",
      project_url: "https://git.example.test/team/invest/invest-#{repo}",
      iid: iid,
      title: "Change #{repo} #{iid}",
      url: "https://git.example.test/team/invest/invest-#{repo}/-/merge_requests/#{iid}",
      author: @ann,
      source_branch: "feature/#{repo}-#{iid}",
      target_branch: "develop",
      created_at: "2026-12-01T00:00:00Z",
      updated_at: "2026-12-01T00:00:00Z"
    }

    struct!(base, attrs)
  end

  defp derive(mrs, held \\ %{}), do: Derivation.derive(mrs, "team/invest", held)
  defp pairs(snapshot), do: for(e <- snapshot.edges, do: {e.from, e.to, e.type})

  describe "stacks and bases" do
    test "a merge request targeting another's source branch waits for it" do
      snapshot = derive([mr("backend", 1), mr("backend", 2, target_branch: "feature/backend-1")])

      assert pairs(snapshot) == [{"backend!1", "backend!2", :stack}]
    end

    test "a target with no merge request is a Base Branch that waits for the merge requests it holds" do
      mrs = [
        mr("backend", 1),
        mr("backend", 2),
        mr("backend", 3, target_branch: "no-ticket/lane-base")
      ]

      held = %{{1, "no-ticket/lane-base"} => [2, 1, 2, 99]}

      snapshot = derive(mrs, held)

      assert [%{id: "backend:no-ticket/lane-base", held: [1, 2, 99], kind: :base}] =
               snapshot.base_branches

      assert pairs(snapshot) == [
               {"backend!1", "backend:no-ticket/lane-base", :holds},
               {"backend!2", "backend:no-ticket/lane-base", :holds},
               {"backend:no-ticket/lane-base", "backend!3", :base}
             ]
    end

    test "asks the Forge about each Base Branch once, and about no branch that has a merge request" do
      mrs = [
        mr("backend", 1),
        mr("backend", 2, target_branch: "feature/backend-1"),
        mr("backend", 3, target_branch: "lane"),
        mr("backend", 4, target_branch: "lane")
      ]

      assert Derivation.base_lookups(mrs) == [
               %{project_id: 1, default_branch: "develop", branch: "lane"}
             ]
    end
  end

  describe "what a description says" do
    test "a sentence with a waiting keyword makes a Dependency on the merge requests it names, and keeps the sentence" do
      mrs = [
        mr("backend", 1),
        mr("backend", 2, description: "Some context. Not mergeable before !1.")
      ]

      snapshot = derive(mrs)

      assert [
               %{
                 from: "backend!1",
                 to: "backend!2",
                 type: :needs,
                 quote: "Not mergeable before !1."
               }
             ] = snapshot.edges

      assert [%{quotes: ["Not mergeable before !1."]}] =
               Enum.filter(snapshot.merge_requests, &(&1.iid == 2))
    end

    test "names another repository by its project or its short name" do
      mrs = [
        mr("backend", 1),
        mr("frontend", 1, description: "Needs backend !1\nand also builds on shop-backend !1")
      ]

      assert pairs(derive(mrs)) == [{"backend!1", "frontend!1", :needs}]
    end

    test "only what follows the keyword is declared; what comes before is only mentioned" do
      mrs = [
        mr("backend", 1),
        mr("backend", 2),
        mr("backend", 3, description: "!1 is related. Needs !2.")
      ]

      snapshot = derive(mrs)

      assert pairs(snapshot) == [{"backend!2", "backend!3", :needs}]
      assert [%{mentions: ["backend!1"]}] = Enum.filter(snapshot.merge_requests, &(&1.iid == 3))
    end

    test "a sentence starting with Not in this MR declares nothing" do
      mrs = [
        mr("backend", 1),
        mr("backend", 2, description: "> **Not in this MR**: needs !1 to be built")
      ]

      assert derive(mrs).edges == []
    end

    test "\"the backend MR\" means the one of the same ticket, or the same branch" do
      mrs = [
        mr("backend", 1, title: "Thing [CU-abc]"),
        mr("backend", 2, title: "Other [CU-zzz]"),
        mr("frontend", 1, title: "Thing [CU-abc]", description: "Merges after the backend MR.")
      ]

      assert pairs(derive(mrs)) == [{"backend!1", "frontend!1", :needs}]
    end

    test "a sibling reference that carries a number is read as that number only" do
      mrs = [
        mr("backend", 1, title: "Thing [CU-abc]"),
        mr("backend", 2),
        mr("frontend", 1, title: "Thing [CU-abc]", description: "Depends on the backend MR !2.")
      ]

      assert pairs(derive(mrs)) == [{"backend!2", "frontend!1", :needs}]
    end

    test "a Dependency the branches prove wins over the same one the description declares" do
      mrs = [
        mr("backend", 1),
        mr("backend", 2, target_branch: "feature/backend-1", description: "Stacked on !1.")
      ]

      assert [%{type: :stack, quote: nil}] = derive(mrs).edges
    end

    test "refers only to merge requests that are open" do
      mrs = [mr("backend", 1, description: "Needs !77 and !1.")]

      assert derive(mrs).edges == []
    end

    test "reads the number's repository from the group's own project names" do
      patterns = Descriptions.patterns("invest", ["backend", "frontend"])

      assert Descriptions.all_references("see shop-frontend !4, backend MR !9 and !2", patterns) ==
               [{"shop-frontend", "", 4}, {"", "backend", 9}, {"", "", 2}]
    end
  end

  describe "reduction" do
    defp edge(from, to, type), do: %{from: from, to: to, type: type, quote: nil}

    test "drops a description's Dependency that a longer path already implies" do
      edges = [edge("a", "b", :stack), edge("b", "c", :stack), edge("a", "c", :needs)]

      assert {[%{from: "a", to: "b"}, %{from: "b", to: "c"}], [{"a", "c", :implied}]} =
               Reduction.reduce(edges)
    end

    test "never drops a stack, even when a longer path implies it" do
      edges = [edge("a", "b", :stack), edge("b", "c", :stack), edge("a", "c", :stack)]

      assert {kept, []} = Reduction.reduce(edges)
      assert length(kept) == 3
    end

    test "cuts the first of two descriptions that wait on each other, so the map can be laid out" do
      edges = [edge("a", "b", :needs), edge("b", "a", :needs)]

      assert {[%{from: "b", to: "a"}], [{"a", "b", :cycle}]} = Reduction.reduce(edges)
    end

    test "cuts a description's edge before a stack's when they close a cycle" do
      edges = [edge("a", "b", :stack), edge("b", "a", :needs)]

      assert {[%{type: :stack}], [{"b", "a", :cycle}]} = Reduction.reduce(edges)
    end
  end

  describe "state and whose move it is" do
    defp review(attrs) do
      Map.merge(
        %{
          draft: false,
          conflicts: false,
          pipeline: nil,
          threads_open: false,
          approved_by: [],
          reviewers: [],
          assignees: [],
          author: @ann,
          bot: false
        },
        Map.new(attrs)
      )
    end

    test "a draft is the author's to finish, whatever else is wrong" do
      assert %{state: :draft, ball: ["ann"], move: "finish the draft"} =
               State.of(review(draft: true, conflicts: true), [])
    end

    test "conflicts, a failed pipeline and open threads are the author's, in that order" do
      assert %{state: :conflict} =
               State.of(review(conflicts: true, pipeline: "failed", threads_open: true), [])

      assert %{state: :ci, ball: ["ann"]} =
               State.of(review(pipeline: "failed", threads_open: true), [])

      assert %{state: :threads, move: "resolve the open threads"} =
               State.of(review(threads_open: true), [])
    end

    test "an approved merge request that waits for none is ready, for its assignee or else its author" do
      approved = [@rae]

      assert %{state: :ready, ball: ["ann"], move: "merge"} =
               State.of(review(approved_by: approved), [])

      assert %{state: :ready, ball: ["rae"]} =
               State.of(review(approved_by: approved, assignees: [@rae]), [])
    end

    test "an approved merge request that waits for others is nobody's move" do
      assert %{state: :approved, ball: []} = State.of(review(approved_by: [@rae]), ["backend!1"])
    end

    test "one with reviewers is theirs to review, one without is the author's to ask for a review" do
      assert %{state: :review, ball: ["rae"], move: "review"} =
               State.of(review(reviewers: [@rae]), [])

      assert %{state: :review, ball: ["ann"], move: "ask for a review"} = State.of(review([]), [])
    end

    test "a bot's merge request with no reviewer is nobody's to ask, but to review and merge" do
      assert %{state: :review, ball: [], move: "review and merge"} =
               State.of(review(bot: true), [])
    end
  end
end
