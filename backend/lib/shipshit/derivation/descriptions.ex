defmodule Shipshit.Derivation.Descriptions do
  @moduledoc """
  What a Merge Request's description says about what it waits for.

  A sentence that holds a waiting keyword ("Not mergeable before !33", "Needs backend !37",
  "Stacked on", "Merges after", "waits on", "builds on" ...) declares a `:needs` Dependency on
  every Merge Request it names after the keyword. "The backend MR" without a number means the
  Merge Request of the same ticket (or branch) in that repository. A sentence that starts with
  "Not in this MR" is about what the Merge Request leaves out, and declares nothing. A Merge
  Request named elsewhere in the description is only mentioned.
  """

  @keyword ~r/not mergeable (?:before|yet)|nor before|merges? after|stacked on|waits on|builds on|depends on|blocked by|\bneeds\b|\brequires\b/iu
  @sentence ~r/(?<=[.?])[*_]*\s+|\n+/u
  @leading ~r/^[\s>*_\-]+/u
  @markup ~r/[*_`>]/u
  @quote_limit 400

  @typedoc """
  The patterns of one group, from the names of its repositories: `prefix` is what every
  project's path starts with (`invest-`), `repos` their short names (`backend`).
  """
  @type patterns :: %{ref: Regex.t(), sibling: Regex.t()}

  @doc """
  The reference and sibling patterns for a group whose projects are called `<prefix>-<repo>`
  and whose short repository names are `repos`.
  """
  @spec patterns(String.t(), [String.t()]) :: patterns()
  def patterns(prefix, repos) do
    prefix = Regex.escape(prefix)

    names =
      repos
      |> Enum.sort_by(&{-String.length(&1), &1})
      |> Enum.map_join("|", &Regex.escape/1)

    %{
      ref:
        Regex.compile!("(?:(#{prefix}-[a-z]+)\\s?|\\b(#{names})(?:\\s+MR)?\\s+)?!(\\d+)", "iu"),
      sibling:
        Regex.compile!("\\bthe (#{names}) MR\\b(?!\\s+(?:#{prefix}-[a-z]+\\s?)?!\\d)", "iu")
    }
  end

  @typedoc "A reference as written: the optional project name, the optional short name, the number."
  @type ref :: {String.t(), String.t(), pos_integer()}

  @doc """
  The sentences of `description` that declare a wait: `{quote, references, siblings}` for each,
  where `quote` is the cleaned text (at most #{@quote_limit} characters), `references` are the
  Merge Requests named from the keyword on, and `siblings` the repositories named as "the
  backend MR".
  """
  @spec declarations(String.t(), patterns()) :: [{String.t(), [ref()], [String.t()]}]
  def declarations(description, patterns) do
    for sentence <- Regex.split(@sentence, description),
        keyword = Regex.run(@keyword, sentence, return: :index),
        not skipped?(sentence),
        {start, _length} = hd(keyword),
        references = references(patterns.ref, sentence, start),
        siblings = siblings(patterns.sibling, sentence),
        references != [] or siblings != [] do
      {clean(sentence), references, siblings}
    end
  end

  @doc "Every reference in `text`, wherever it is."
  @spec all_references(String.t(), patterns()) :: [ref()]
  def all_references(text, patterns), do: references(patterns.ref, text, 0)

  defp skipped?(sentence) do
    plain = Regex.replace(@leading, sentence, "")
    String.starts_with?(String.downcase(plain), "not in this mr")
  end

  defp clean(sentence) do
    sentence
    |> then(&Regex.replace(@markup, &1, ""))
    |> then(&Regex.replace(~r/\s+/u, &1, " "))
    |> String.trim()
    |> String.slice(0, @quote_limit)
  end

  # Python's `finditer(sentence, pos)`: the search starts at `from`, but what is before it still
  # counts for `\b`.
  defp references(regex, text, from) do
    case :re.run(text, regex.re_pattern, [:global, {:offset, from}, {:capture, :all, :index}]) do
      {:match, matches} -> Enum.map(matches, &reference(text, &1))
      :nomatch -> []
    end
  end

  defp reference(text, [_whole, project, repo, number]) do
    {slice(text, project), slice(text, repo), text |> slice(number) |> String.to_integer()}
  end

  defp siblings(regex, sentence) do
    regex
    |> Regex.scan(sentence, capture: :all_but_first)
    |> Enum.map(fn [name] -> String.downcase(name) end)
  end

  defp slice(_text, {-1, _}), do: ""
  defp slice(text, {start, length}), do: binary_part(text, start, length)
end
