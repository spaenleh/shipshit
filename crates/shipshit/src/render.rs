//! The text the CLI prints for what the app answered (`--json` prints the answer itself). The
//! shape of the text is for people and agents to read; it is documented in
//! `skills/shipshit/SKILL.md`, and changing it needs a test.

use serde_json::Value;
use std::fmt::Write;

fn s<'a>(v: &'a Value, key: &str) -> &'a str {
    v[key].as_str().unwrap_or_default()
}

fn list<'a>(v: &'a Value, key: &str) -> &'a [Value] {
    v[key].as_array().map_or(&[], Vec::as_slice)
}

fn strings(v: &Value, key: &str) -> Vec<String> {
    list(v, key).iter().filter_map(|x| x.as_str().map(str::to_owned)).collect()
}

/// The words for a state, as the page shows them.
fn state(name: &str) -> &str {
    match name {
        "draft" => "draft",
        "conflict" => "conflict",
        "ci" => "pipeline failed",
        "threads" => "open threads",
        "review" => "in review",
        "approved" => "approved, waiting",
        "ready" => "ready to merge",
        other => other,
    }
}

fn names(people: &[Value]) -> String {
    let all: Vec<&str> = people.iter().map(|p| s(p, "username")).collect();
    if all.is_empty() { "nobody".to_owned() } else { all.join(", ") }
}

/// "ann: merge" or, when it is nobody's move, just the move.
fn the_move(mr: &Value) -> String {
    let ball = strings(mr, "ball");
    if ball.is_empty() { s(mr, "move").to_owned() } else { format!("{}: {}", ball.join(", "), s(mr, "move")) }
}

/// The line that says which Group and how old the data is.
pub fn group_line(group: &Value) -> String {
    let path = s(group, "path");
    match group["refreshed_at"].as_str() {
        Some(at) => format!("{path} on {} (data from {at})", s(group, "host")),
        None => format!("{path} on {} (not refreshed yet; run `shipshit refresh`)", s(group, "host")),
    }
}

/// `shipshit first`.
pub fn first(reply: &Value) -> String {
    let mut out = format!("Merge these first in {}\n", group_line(&reply["group"]));
    let mrs = list(reply, "merge_requests");
    if mrs.is_empty() {
        out.push_str("Nothing holds anything back.\n");
    }
    for mr in mrs {
        let direct = strings(mr, "directly_unblocks").join(", ");
        let _ = writeln!(
            out,
            "{:<18} {:<17} {}  [holds {}{}]",
            s(mr, "id"),
            state(s(mr, "state")),
            the_move(mr),
            list(mr, "unblocks").len(),
            if direct.is_empty() { String::new() } else { format!(", directly {direct}") },
        );
        let _ = writeln!(out, "  {}", s(mr, "title"));
    }
    out
}

/// `shipshit moves`.
pub fn moves(reply: &Value) -> String {
    let mut out = format!("Whose move, in {}\n", group_line(&reply["group"]));
    let people = list(reply, "people");
    if people.is_empty() {
        out.push_str("Nobody has a move.\n");
    }
    for person in people {
        let mrs = list(person, "merge_requests");
        let _ = writeln!(out, "{} ({}): {} to do", s(person, "username"), s(person, "name"), mrs.len());
        for mr in mrs {
            let holds = list(mr, "unblocks").len();
            let _ = writeln!(
                out,
                "  {:<18} {}{}",
                s(mr, "id"),
                s(mr, "move"),
                if holds > 0 { format!("  [holds {holds}]") } else { String::new() }
            );
        }
    }
    out
}

/// `shipshit show`.
pub fn show(mr: &Value) -> String {
    let mut out = String::new();
    if s(mr, "kind") == "base" {
        let _ = writeln!(out, "{}  (base branch, never merged)", s(mr, "id"));
        let _ = writeln!(out, "  {}", s(mr, "url"));
        let held: Vec<String> = list(mr, "held").iter().map(|n| format!("!{n}")).collect();
        let _ = writeln!(out, "  holds: {}", if held.is_empty() { "unknown".to_owned() } else { held.join(" ") });
    } else {
        let _ = writeln!(out, "{}  {}", s(mr, "id"), s(mr, "title"));
        let _ = writeln!(out, "  {}", s(mr, "url"));
        let _ = writeln!(out, "  state: {}; {}", state(s(mr, "state")), the_move(mr));
        let _ = writeln!(out, "  author: {}", s(&mr["author"], "username"));
        let _ = writeln!(out, "  reviewers: {}", names(list(mr, "reviewers")));
        let _ = writeln!(out, "  approved by: {}", names(list(mr, "approved_by")));
        let _ = writeln!(out, "  branch: {} -> {}", s(mr, "source_branch"), s(mr, "target_branch"));
        let _ = writeln!(out, "  pipeline: {}", mr["pipeline"].as_str().unwrap_or("none"));
        if let Some(ticket) = mr["ticket"].as_str() {
            let _ = writeln!(out, "  ticket: CU-{ticket} (https://app.clickup.com/t/{ticket})");
        }
    }
    related(&mut out, "Has to merge first", list(mr, "has_to_merge_first"));
    related(&mut out, "Waits for this", list(mr, "waits_for_this"));
    related(&mut out, "Same ticket in another repository", list(mr, "same_ticket"));
    related(&mut out, "Also mentions", list(mr, "mentions"));
    let quotes = strings(mr, "quotes");
    if !quotes.is_empty() {
        out.push_str("What its description says:\n");
        for quote in quotes {
            let _ = writeln!(out, "  \"{quote}\"");
        }
    }
    out
}

fn related(out: &mut String, heading: &str, items: &[Value]) {
    if items.is_empty() {
        return;
    }
    let _ = writeln!(out, "{heading} ({}):", items.len());
    for item in items.iter().filter(|i| !i.is_null()) {
        if s(item, "kind") == "base" {
            let _ = writeln!(out, "  {}  (base branch)", s(item, "id"));
        } else {
            let _ = writeln!(out, "  {:<18} {:<17} {}", s(item, "id"), state(s(item, "state")), s(item, "title"));
        }
    }
}

/// `shipshit map`: every Merge Request by repository, then the Dependencies.
pub fn map(reply: &Value) -> String {
    let mut out = format!("Open merge requests in {}\n", group_line(&reply["group"]));
    let mut repos: Vec<&str> = list(reply, "merge_requests").iter().map(|m| s(m, "repo")).collect();
    repos.sort_unstable();
    repos.dedup();
    for repo in repos {
        let _ = writeln!(out, "\n{repo}");
        for mr in list(reply, "merge_requests").iter().filter(|m| s(m, "repo") == repo) {
            let waits = strings(mr, "waits_for");
            let _ = writeln!(
                out,
                "  {:<18} {:<17} {}  {}{}",
                s(mr, "id"),
                state(s(mr, "state")),
                the_move(mr),
                s(mr, "title"),
                if waits.is_empty() { String::new() } else { format!("  [waits for {}]", waits.join(", ")) },
            );
        }
    }
    let bases = list(reply, "base_branches");
    if !bases.is_empty() {
        out.push_str("\nBase branches (never merged)\n");
        for base in bases {
            let held: Vec<String> = list(base, "held").iter().map(|n| format!("!{n}")).collect();
            let _ = writeln!(out, "  {}  holds {}", s(base, "id"), held.join(" "));
        }
    }
    let deps = list(reply, "dependencies");
    let _ = writeln!(out, "\nDependencies ({}): the first has to merge before the second", deps.len());
    for dep in deps {
        let _ = writeln!(out, "  {} -> {}  ({})", s(dep, "from"), s(dep, "to"), s(dep, "type"));
    }
    out
}

/// `shipshit refresh` and `shipshit watch`.
pub fn group(reply: &Value) -> String {
    format!("Watching {}\n", group_line(reply))
}
