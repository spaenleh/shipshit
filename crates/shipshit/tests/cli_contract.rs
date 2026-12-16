//! The CLI's contract with agents: what it sends the app, what it prints, its exit codes. The
//! app is a stand-in on a unix socket that answers what the test says; the real backend is
//! exercised by the end-to-end tests in `backend/test/e2e`.

use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixListener;
use std::path::PathBuf;
use std::process::{Command, Output};
use std::sync::mpsc::{self, Receiver};
use std::thread::JoinHandle;

use serde_json::{Value, json};

/// A stand-in app: serves one connection per canned reply, in order, and reports each request.
struct FakeApp {
    dir: tempfile::TempDir,
    requests: Receiver<Value>,
    thread: Option<JoinHandle<()>>,
}

impl FakeApp {
    fn start(replies: Vec<Value>) -> FakeApp {
        // A socket path must stay short (macOS allows about 104 bytes), so the directory is a
        // short one under the system's temp directory.
        let dir = tempfile::Builder::new().prefix("shs").tempdir().unwrap();
        let listener = UnixListener::bind(dir.path().join("shipshit.sock")).unwrap();
        let (sender, requests) = mpsc::channel();
        let thread = std::thread::spawn(move || {
            for reply in replies {
                let (stream, _) = listener.accept().unwrap();
                let mut line = String::new();
                BufReader::new(&stream).read_line(&mut line).unwrap();
                sender.send(serde_json::from_str(&line).unwrap()).unwrap();
                let mut stream = stream;
                writeln!(stream, "{reply}").unwrap();
            }
        });
        FakeApp { dir, requests, thread: Some(thread) }
    }

    fn run(&self, args: &[&str]) -> Output {
        Command::new(env!("CARGO_BIN_EXE_shipshit"))
            .args(args)
            .env("SHIPSHIT_STATE_DIR", self.dir.path())
            .env("SHIPSHIT_NO_LAUNCH", "1")
            .output()
            .unwrap()
    }

    fn request(&self) -> Value {
        self.requests.recv_timeout(std::time::Duration::from_secs(5)).unwrap()
    }
}

impl Drop for FakeApp {
    fn drop(&mut self) {
        if let Some(thread) = self.thread.take() {
            // A test that served fewer connections than it prepared leaves the thread waiting.
            if thread.is_finished() {
                let _ = thread.join();
            }
        }
    }
}

fn ok(body: Value) -> Value {
    json!({"v": 1, "ok": body})
}

fn err(code: &str, message: &str) -> Value {
    json!({"v": 1, "err": {"code": code, "message": message}})
}

fn group() -> Value {
    json!({"host": "git.example.test", "path": "team/invest", "refreshed_at": "2026-12-16T15:29:22Z"})
}

fn mr(id: &str, state: &str, ball: &[&str], mv: &str, unblocks: &[&str]) -> Value {
    json!({
        "id": id, "kind": "mr", "repo": id.split('!').next().unwrap(), "iid": 34, "title": format!("Change {id}"),
        "url": format!("https://git.example.test/{id}"), "state": state, "ball": ball, "move": mv,
        "author": {"username": "ann", "name": "Ann"}, "reviewers": [{"username": "rae", "name": "Rae"}],
        "approved_by": [], "source_branch": "feature/x", "target_branch": "develop", "pipeline": "success",
        "ticket": "abc123", "waits_for": [], "unblocks": unblocks, "quotes": []
    })
}

fn stdout(output: &Output) -> String {
    String::from_utf8_lossy(&output.stdout).into_owned()
}

fn stderr(output: &Output) -> String {
    String::from_utf8_lossy(&output.stderr).into_owned()
}

#[test]
fn first_sends_first_and_prints_what_to_merge_first() {
    let mut merge = mr("backend!34", "ready", &["ann"], "merge", &["backend!37", "backend!40"]);
    merge["directly_unblocks"] = json!(["backend!37"]);
    let app = FakeApp::start(vec![ok(json!({"group": group(), "merge_requests": [merge]}))]);

    let output = app.run(&["first"]);

    assert_eq!(app.request(), json!({"v": 1, "op": "first"}));
    assert!(output.status.success());
    let text = stdout(&output);
    assert!(
        text.starts_with("Merge these first in team/invest on git.example.test (data from 2026-12-16T15:29:22Z)\n")
    );
    assert!(text.contains("backend!34"));
    assert!(text.contains("ready to merge"));
    assert!(text.contains("ann: merge"));
    assert!(text.contains("[holds 2, directly backend!37]"));
    assert!(text.contains("  Change backend!34"));
}

#[test]
fn first_with_nothing_holding_anything_back_says_so() {
    let app = FakeApp::start(vec![ok(json!({"group": group(), "merge_requests": []}))]);

    let output = app.run(&["first"]);

    assert!(stdout(&output).ends_with("Nothing holds anything back.\n"));
}

#[test]
fn json_prints_the_answer_itself_and_nothing_else() {
    let answer = json!({"group": group(), "merge_requests": []});
    let app = FakeApp::start(vec![ok(answer.clone())]);

    let output = app.run(&["first", "--json"]);

    assert!(output.status.success());
    assert_eq!(serde_json::from_str::<Value>(&stdout(&output)).unwrap(), answer);
    assert_eq!(stderr(&output), "");
}

#[test]
fn a_group_never_refreshed_says_to_refresh() {
    let never = json!({"host": "git.example.test", "path": "team/invest", "refreshed_at": null});
    let app = FakeApp::start(vec![ok(json!({"group": never, "merge_requests": []}))]);

    let output = app.run(&["first"]);

    assert!(stdout(&output).contains("not refreshed yet; run `shipshit refresh`"));
}

#[test]
fn moves_sends_the_person_when_given_and_prints_what_they_can_do() {
    let person = json!({
        "username": "ann", "name": "Ann",
        "merge_requests": [mr("backend!34", "ready", &["ann"], "merge", &["backend!37"])]
    });
    let app = FakeApp::start(vec![ok(json!({"group": group(), "people": [person]}))]);

    let output = app.run(&["moves", "--person", "ann"]);

    assert_eq!(app.request(), json!({"v": 1, "op": "moves", "person": "ann"}));
    let text = stdout(&output);
    assert!(text.contains("ann (Ann): 1 to do"));
    assert!(text.contains("backend!34") && text.contains("merge  [holds 1]"));
}

#[test]
fn moves_without_a_person_asks_for_everyone_and_says_when_nobody_has_a_move() {
    let app = FakeApp::start(vec![ok(json!({"group": group(), "people": []}))]);

    let output = app.run(&["moves"]);

    assert_eq!(app.request(), json!({"v": 1, "op": "moves"}));
    assert!(stdout(&output).ends_with("Nobody has a move.\n"));
}

#[test]
fn show_sends_the_id_and_prints_what_blocks_it_and_what_it_blocks() {
    let mut detail = mr("backend!37", "review", &["rae"], "review", &["backend!51"]);
    detail["has_to_merge_first"] = json!([
        {"id": "backend!34", "kind": "mr", "title": "Audit", "state": "ready", "ball": ["ann"], "move": "merge"},
        {"id": "backend:lane", "kind": "base", "title": "lane", "url": "u"}
    ]);
    detail["waits_for_this"] = json!([{"id": "backend!51", "kind": "mr", "title": "Tables", "state": "draft"}]);
    detail["quotes"] = json!(["Stacked on !34."]);
    let app = FakeApp::start(vec![ok(detail)]);

    let output = app.run(&["show", "backend!37"]);

    assert_eq!(app.request(), json!({"v": 1, "op": "mr", "id": "backend!37"}));
    let text = stdout(&output);
    assert!(text.starts_with("backend!37  Change backend!37\n"));
    assert!(text.contains("state: in review; rae: review"));
    assert!(text.contains("ticket: CU-abc123 (https://app.clickup.com/t/abc123)"));
    assert!(text.contains("Has to merge first (2):"));
    assert!(text.contains("backend:lane  (base branch)"));
    assert!(text.contains("Waits for this (1):"));
    assert!(text.contains("What its description says:\n  \"Stacked on !34.\""));
}

#[test]
fn refresh_sends_refresh_and_says_what_is_watched() {
    let app = FakeApp::start(vec![ok(group())]);

    let output = app.run(&["refresh"]);

    assert_eq!(app.request(), json!({"v": 1, "op": "refresh"}));
    assert_eq!(stdout(&output), "Watching team/invest on git.example.test (data from 2026-12-16T15:29:22Z)\n");
}

#[test]
fn watch_chooses_the_group_and_then_refreshes_it() {
    let app = FakeApp::start(vec![
        ok(json!({"host": "git.example.test", "path": "team/invest", "refreshed_at": null})),
        ok(group()),
    ]);

    let output = app.run(&["watch", "git.example.test", "team/invest"]);

    assert_eq!(app.request(), json!({"v": 1, "op": "watch", "host": "git.example.test", "path": "team/invest"}));
    assert_eq!(app.request(), json!({"v": 1, "op": "refresh"}));
    assert!(stdout(&output).contains("data from 2026-12-16T15:29:22Z"));
}

#[test]
fn watch_with_no_refresh_only_chooses() {
    let never = json!({"host": "git.example.test", "path": "team/invest", "refreshed_at": null});
    let app = FakeApp::start(vec![ok(never)]);

    let output = app.run(&["watch", "git.example.test", "team/invest", "--no-refresh"]);

    assert_eq!(app.request()["op"], "watch");
    assert!(output.status.success());
    assert!(stdout(&output).contains("not refreshed yet"));
}

#[test]
fn map_prints_each_repository_the_base_branches_and_the_dependencies() {
    let mut waiting = mr("backend!37", "review", &["rae"], "review", &[]);
    waiting["waits_for"] = json!(["backend!34"]);
    let reply = json!({
        "group": group(),
        "merge_requests": [mr("backend!34", "ready", &["ann"], "merge", &["backend!37"]), waiting],
        "base_branches": [{"id": "backend:lane", "kind": "base", "held": [34, 36]}],
        "dependencies": [{"from": "backend!34", "to": "backend!37", "type": "stack", "quote": null}]
    });
    let app = FakeApp::start(vec![ok(reply)]);

    let text = stdout(&app.run(&["map"]));

    assert!(text.contains("\nbackend\n"));
    assert!(text.contains("[waits for backend!34]"));
    assert!(text.contains("backend:lane  holds !34 !36"));
    assert!(
        text.contains(
            "Dependencies (1): the first has to merge before the second\n  backend!34 -> backend!37  (stack)"
        )
    );
}

#[test]
fn an_error_goes_to_stderr_with_a_failing_exit_code_and_nothing_on_stdout() {
    let app = FakeApp::start(vec![err("not_found", "no merge request or base branch backend!999 in the last refresh")]);

    let output = app.run(&["show", "backend!999"]);

    assert_eq!(output.status.code(), Some(1));
    assert_eq!(stdout(&output), "");
    assert_eq!(stderr(&output), "shipshit: no merge request or base branch backend!999 in the last refresh\n");
}

#[test]
fn no_access_says_where_to_set_a_token() {
    let app = FakeApp::start(vec![err("no_access", "git.example.test refused the token")]);

    let output = app.run(&["refresh"]);

    assert_eq!(output.status.code(), Some(1));
    assert!(stderr(&output).contains("git.example.test refused the token; open Settings in the app to save a token"));
}

#[test]
fn a_running_app_with_another_protocol_version_is_told_apart() {
    let app = FakeApp::start(vec![json!({"v": 7, "ok": {}})]);

    let output = app.run(&["first"]);

    assert_eq!(output.status.code(), Some(1));
    assert!(stderr(&output).contains("speaks protocol 7, this CLI 1; restart shipshit"));
}

#[test]
fn an_app_that_hangs_up_before_answering_says_to_run_it_again() {
    let dir = tempfile::Builder::new().prefix("shs").tempdir().unwrap();
    let listener = UnixListener::bind(dir.path().join("shipshit.sock")).unwrap();
    std::thread::spawn(move || drop(listener.accept()));

    let output = Command::new(env!("CARGO_BIN_EXE_shipshit"))
        .args(["first"])
        .env("SHIPSHIT_STATE_DIR", dir.path())
        .env("SHIPSHIT_NO_LAUNCH", "1")
        .output()
        .unwrap();

    assert_eq!(output.status.code(), Some(1));
    assert!(stderr(&output).contains("restarted (or quit) before it answered; run the command again"));
}

#[test]
fn without_an_app_and_with_launching_off_it_fails_saying_so() {
    let dir = tempfile::Builder::new().prefix("shs").tempdir().unwrap();

    let output = Command::new(env!("CARGO_BIN_EXE_shipshit"))
        .args(["first"])
        .env("SHIPSHIT_STATE_DIR", dir.path())
        .env("SHIPSHIT_NO_LAUNCH", "1")
        .output()
        .unwrap();

    assert_eq!(output.status.code(), Some(1));
    assert_eq!(stderr(&output), "shipshit: the shipshit app isn't running, and SHIPSHIT_NO_LAUNCH is set\n");
}

#[test]
fn the_socket_and_the_log_are_where_the_backend_expects_them() {
    // The backend follows the same rule (`Shipshit.RuntimeDir`), so the two agree on the socket.
    let paths = shipshit::Paths::new(PathBuf::from("/s"), PathBuf::from("/r"));

    assert_eq!(paths.socket(), PathBuf::from("/r/shipshit.sock"));
    assert_eq!(paths.app_log(), PathBuf::from("/s/app.log"));
}

#[test]
fn version_and_help_are_for_agents_too() {
    let version = Command::new(env!("CARGO_BIN_EXE_shipshit")).arg("--version").output().unwrap();
    let help = Command::new(env!("CARGO_BIN_EXE_shipshit")).arg("--help").output().unwrap();

    assert_eq!(stdout(&version), format!("shipshit {}\n", env!("CARGO_PKG_VERSION")));
    let help = stdout(&help);
    for command in ["map", "first", "moves", "show", "refresh", "watch", "app"] {
        assert!(help.contains(&format!("\n  {command}")), "help lists {command}");
    }
    assert!(help.contains("For agents:"));
    assert!(help.contains("SHIPSHIT_HEADLESS=1"));
    assert!(help.contains("Errors go to stderr with a non-zero exit status."));
}

#[test]
fn agent_help_prints_the_skill_without_its_front_matter() {
    let output = Command::new(env!("CARGO_BIN_EXE_shipshit")).arg("agent-help").output().unwrap();

    let text = stdout(&output);
    assert!(output.status.success());
    assert!(text.starts_with("# shipshit\n"));
    for command in ["first", "moves", "show", "map", "refresh", "watch"] {
        assert!(text.contains(&format!("`shipshit {command}")), "the guide names {command}");
    }
    assert!(!text.contains("name: shipshit"));
}

#[test]
fn the_skill_documents_every_command_the_cli_has() {
    let help = Command::new(env!("CARGO_BIN_EXE_shipshit")).arg("--help").output().unwrap();
    let skill = include_str!("../../../skills/shipshit/SKILL.md");

    let commands: Vec<String> = stdout(&help)
        .lines()
        .skip_while(|l| !l.starts_with("Commands:"))
        .skip(1)
        .take_while(|l| l.starts_with("  "))
        .filter_map(|l| l.split_whitespace().next().map(str::to_owned))
        .filter(|c| c != "help")
        .collect();

    assert!(commands.len() >= 8, "{commands:?}");
    for command in commands {
        assert!(skill.contains(&format!("shipshit {command}")), "the skill documents `{command}`");
    }
}

#[test]
fn update_with_a_release_server_that_has_nothing_newer_says_it_is_up_to_date() {
    let mut github = mockito::Server::new();
    let _list =
        github.mock("GET", "/repos/acme/shipshit/releases").match_query(mockito::Matcher::Any).with_body("[]").create();
    let dir = tempfile::Builder::new().prefix("shs").tempdir().unwrap();

    let output = Command::new(env!("CARGO_BIN_EXE_shipshit"))
        .arg("update")
        .env("SHIPSHIT_STATE_DIR", dir.path())
        .env("SHIPSHIT_RELEASES_API", format!("{}/repos/acme/shipshit", github.url()))
        .output()
        .unwrap();

    assert!(output.status.success(), "{}", stderr(&output));
    assert_eq!(stdout(&output), format!("shipshit {} is up to date\n", env!("CARGO_PKG_VERSION")));
}

#[test]
fn update_without_reaching_the_releases_fails_on_stderr() {
    let dir = tempfile::Builder::new().prefix("shs").tempdir().unwrap();

    let output = Command::new(env!("CARGO_BIN_EXE_shipshit"))
        .arg("update")
        .env("SHIPSHIT_STATE_DIR", dir.path())
        .env("SHIPSHIT_RELEASES_API", "http://127.0.0.1:1/repos/acme/shipshit")
        .output()
        .unwrap();

    assert_eq!(output.status.code(), Some(1));
    assert!(stderr(&output).contains("can't look for a newer release of shipshit"));
}
