//! The shell's hold on a backend process, with a stand-in for the backend: a shell script that
//! serves nothing but obeys the same contract (reads the environment, ends when stdin closes).

use std::fs;
use std::net::TcpListener;
use std::os::unix::fs::PermissionsExt;
use std::process::Command;
use std::time::{Duration, Instant};

use shipshit_shell::{Backend, ReadyError, Source, SourceError};

fn script(dir: &std::path::Path, body: &str) -> Command {
    let path = dir.join("backend.sh");
    fs::write(&path, format!("#!/bin/sh\n{body}\n")).unwrap();
    fs::set_permissions(&path, fs::Permissions::from_mode(0o755)).unwrap();
    Command::new(path)
}

#[test]
fn the_backend_is_given_a_port_a_token_and_the_stop_on_eof_switch() {
    let dir = tempfile::tempdir().unwrap();
    let out = dir.path().join("env.txt");
    let command = script(
        dir.path(),
        &format!("echo \"$SHIPSHIT_PORT $SHIPSHIT_TOKEN $SHIPSHIT_EXIT_ON_STDIN_EOF\" > {}", out.display()),
    );

    let mut backend = Backend::launch(command).unwrap();
    let deadline = Instant::now() + Duration::from_secs(5);
    while backend.exited().is_none() && Instant::now() < deadline {
        std::thread::sleep(Duration::from_millis(10));
    }

    let seen = fs::read_to_string(out).unwrap();
    assert_eq!(seen.trim(), format!("{} {} 1", backend.port(), backend.token()));
    assert_eq!(backend.token().len(), 64);
    assert_eq!(backend.window_url(), format!("http://127.0.0.1:{}/?token={}", backend.port(), backend.token()));
}

#[test]
fn a_backend_that_stops_before_it_serves_is_reported_as_exited() {
    let dir = tempfile::tempdir().unwrap();
    let mut backend = Backend::launch(script(dir.path(), "exit 3")).unwrap();

    let result = backend.wait_ready(Duration::from_secs(5));

    assert!(matches!(result, Err(ReadyError::Exited(status)) if status.code() == Some(3)));
}

#[test]
fn a_backend_that_never_serves_times_out() {
    let dir = tempfile::tempdir().unwrap();
    let mut backend = Backend::launch(script(dir.path(), "sleep 30")).unwrap();

    let result = backend.wait_ready(Duration::from_millis(300));

    assert!(matches!(result, Err(ReadyError::TimedOut)));
    backend.stop(Duration::from_millis(100));
}

#[test]
fn stopping_closes_the_backends_stdin_so_it_ends_by_itself() {
    let dir = tempfile::tempdir().unwrap();
    let marker = dir.path().join("saw-eof");
    let command = script(dir.path(), &format!("cat > /dev/null; touch {}", marker.display()));
    let backend = Backend::launch(command).unwrap();

    backend.stop(Duration::from_secs(5));

    assert!(marker.exists(), "the backend should have seen its stdin close");
}

#[test]
fn a_backend_that_ignores_its_stdin_is_killed_after_the_grace() {
    let dir = tempfile::tempdir().unwrap();
    let backend = Backend::launch(script(dir.path(), "exec sleep 30")).unwrap();
    let started = Instant::now();

    backend.stop(Duration::from_millis(200));

    assert!(started.elapsed() < Duration::from_secs(5));
}

#[test]
fn it_waits_until_the_port_accepts_connections() {
    let dir = tempfile::tempdir().unwrap();
    let mut backend = Backend::launch(script(dir.path(), "sleep 30")).unwrap();
    let listener = TcpListener::bind(("127.0.0.1", backend.port())).unwrap();

    let result = backend.wait_ready(Duration::from_secs(5));

    assert!(result.is_ok());
    drop(listener);
    backend.stop(Duration::from_millis(100));
}

#[test]
fn a_release_is_chosen_from_the_environment_and_started_with_start() {
    let dir = tempfile::tempdir().unwrap();
    fs::create_dir(dir.path().join("bin")).unwrap();
    fs::write(dir.path().join("bin/shipshit"), "").unwrap();

    let source = Source::choose(&[], Some(dir.path().to_owned()), cli()).unwrap();

    assert_eq!(source, Source::Release(dir.path().to_owned()));
    let command = source.command();
    assert_eq!(command.get_args().collect::<Vec<_>>(), ["start"]);
}

#[test]
fn dev_mode_runs_mix_in_the_backend_directory() {
    let dir = tempfile::tempdir().unwrap();
    fs::write(dir.path().join("mix.exs"), "").unwrap();
    let args = ["--dev".to_owned(), dir.path().display().to_string()];

    let source = Source::choose(&args, None, cli()).unwrap();

    assert_eq!(source.command().get_program(), "mix");
    assert_eq!(source.path(), dir.path());
}

fn cli() -> std::path::PathBuf {
    std::path::PathBuf::from("/nonexistent/shipshit")
}

#[test]
fn a_release_without_its_script_is_refused() {
    let dir = tempfile::tempdir().unwrap();

    assert_eq!(
        Source::choose(&[], Some(dir.path().to_owned()), cli()),
        Err(SourceError::NotARelease(dir.path().to_owned()))
    );
}

#[test]
fn without_an_override_the_cli_starts_the_backend_it_carries_headless() {
    let dir = tempfile::tempdir().unwrap();
    let binary = dir.path().join("shipshit");
    fs::write(&binary, "").unwrap();

    let source = Source::choose(&[], None, binary.clone()).unwrap();

    assert_eq!(source, Source::Cli(binary));
    assert_eq!(source.command().get_args().collect::<Vec<_>>(), ["app", "--headless"]);
}

#[test]
fn a_missing_cli_says_where_it_looked() {
    assert_eq!(Source::choose(&[], None, cli()), Err(SourceError::NoCli(cli())));
}

#[test]
fn only_the_backends_own_pages_stay_in_the_window() {
    assert!(shipshit_shell::is_backend_page("http://127.0.0.1:4000/", 4000));
    assert!(shipshit_shell::is_backend_page("http://127.0.0.1:4000/?token=abc", 4000));
    assert!(shipshit_shell::is_backend_page("http://127.0.0.1:4000", 4000));
    assert!(!shipshit_shell::is_backend_page("http://127.0.0.1:4001/", 4000));
    assert!(!shipshit_shell::is_backend_page("https://git.example.com/", 4000));
    assert!(!shipshit_shell::is_backend_page("http://127.0.0.1:40000/", 4000));
}
