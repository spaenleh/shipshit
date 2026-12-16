//! On macOS the backend's release sits inside `Shipshit.app` next to the binary, and the shell
//! beside it in `Contents/MacOS`: `shipshit app` finds both there, with nothing set in the
//! environment. The tests lay a bundle out on any system and run a copy of the binary in it.

use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

/// Writes an executable shell script.
fn script(path: &Path, body: &str) {
    fs::write(path, format!("#!/bin/sh\n{body}")).unwrap();
    fs::set_permissions(path, fs::Permissions::from_mode(0o755)).unwrap();
}

/// A bundle with a copy of `shipshit` in it and a fake release that records its arguments and the
/// state directory it was given.
fn bundle(dir: &Path, record: &Path) -> PathBuf {
    let macos = dir.join("Shipshit.app/Contents/MacOS");
    let release_bin = dir.join("Shipshit.app/Contents/Resources/backend/bin");
    fs::create_dir_all(&macos).unwrap();
    fs::create_dir_all(&release_bin).unwrap();
    let exe = macos.join("shipshit");
    fs::copy(env!("CARGO_BIN_EXE_shipshit"), &exe).unwrap();
    fs::set_permissions(&exe, fs::Permissions::from_mode(0o755)).unwrap();
    script(&release_bin.join("shipshit"), &format!("echo \"$@ $SHIPSHIT_STATE_DIR\" > '{}'\n", record.display()));
    exe
}

fn app(exe: &Path, work: &Path, args: &[&str]) -> Command {
    let mut cmd = Command::new(exe);
    cmd.args(args)
        .env("SHIPSHIT_STATE_DIR", work.join("state"))
        .env("SHIPSHIT_RUNTIME_DIR", work.join("run"))
        .env_remove("SHIPSHIT_BACKEND")
        .env_remove("SHIPSHIT_SHELL")
        .stdin(Stdio::null());
    cmd
}

#[test]
fn the_headless_app_runs_the_release_inside_the_bundle() {
    let work = tempfile::tempdir().unwrap();
    let record = work.path().join("backend-ran");
    let exe = bundle(work.path(), &record);

    let out = app(&exe, work.path(), &["app", "--headless"]).output().unwrap();

    assert!(out.status.success(), "stderr: {}", String::from_utf8_lossy(&out.stderr));
    let ran = fs::read_to_string(record).expect("the release ran");
    assert_eq!(ran.trim(), format!("start {}", work.path().join("state").display()));
}

#[test]
fn the_app_hands_over_to_the_shell_inside_the_bundle() {
    let work = tempfile::tempdir().unwrap();
    let exe = bundle(work.path(), &work.path().join("unused"));
    let record = work.path().join("shell-ran");
    script(
        &exe.with_file_name("shipshit-shell"),
        &format!("[ \"$1\" = --version ] && exit 0\necho \"$SHIPSHIT_CLI\" > '{}'\n", record.display()),
    );

    let out = app(&exe, work.path(), &["app"]).output().unwrap();

    assert!(out.status.success(), "stderr: {}", String::from_utf8_lossy(&out.stderr));
    assert_eq!(
        fs::read_to_string(record).expect("the shell ran").trim(),
        exe.canonicalize().unwrap().to_str().unwrap()
    );
}

#[test]
fn a_backend_named_in_the_environment_wins_and_must_be_a_release() {
    let work = tempfile::tempdir().unwrap();
    let exe = bundle(work.path(), &work.path().join("unused"));
    let not_a_release = work.path().join("empty");
    fs::create_dir(&not_a_release).unwrap();

    let out = app(&exe, work.path(), &["app", "--headless"]).env("SHIPSHIT_BACKEND", &not_a_release).output().unwrap();

    assert_eq!(out.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&out.stderr).contains("is not a release of the shipshit backend"));
}

#[test]
fn without_a_backend_anywhere_it_says_how_to_name_one() {
    let work = tempfile::tempdir().unwrap();
    let alone = work.path().join("shipshit");
    fs::copy(env!("CARGO_BIN_EXE_shipshit"), &alone).unwrap();

    let out = app(&alone, work.path(), &["app", "--headless"]).output().unwrap();

    assert_eq!(out.status.code(), Some(1));
    assert!(String::from_utf8_lossy(&out.stderr).contains("set SHIPSHIT_BACKEND to the directory of its release"));
}
