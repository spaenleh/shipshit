//! `shipshit-shell`: the Window. It starts the backend on a free loopback port with a token of this
//! launch only, opens a Tauri webview on the backend's pages, and stops the backend when the
//! Window closes.

#![warn(clippy::unwrap_used)] // Tests may unwrap; production code may not (CODING_STANDARDS.md).

use std::path::PathBuf;
use std::process::ExitCode;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use anyhow::{Context, Result, bail};
use shipshit::Paths;
use shipshit::backend_start::{CLI_ENV, current_exe};
use shipshit_shell::{Backend, Desktop, ReadyError, Source, is_backend_page, open_in_browser, serve};
use tauri::webview::NewWindowResponse;
use tauri::{AppHandle, Manager, RunEvent, WebviewUrl, WebviewWindowBuilder};

/// How long the backend has to start serving: it migrates its database first, and `mix phx.server`
/// compiles first.
const START_TIMEOUT: Duration = Duration::from_secs(120);
/// How long the backend has to stop on its own before it is killed.
const STOP_GRACE: Duration = Duration::from_secs(5);
/// The Window's title: the app's name.
const WINDOW_TITLE: &str = "Shipshit";
/// The size the Window opens at.
const WINDOW_WIDTH: f64 = 1360.0;
const WINDOW_HEIGHT: f64 = 860.0;
/// How often to look whether the backend died under the open Window.
const WATCH: Duration = Duration::from_millis(250);

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.first().map(String::as_str) == Some("--version") {
        println!("shipshit-shell {}", env!("CARGO_PKG_VERSION"));
        return ExitCode::SUCCESS;
    }
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("shipshit: {error:#}");
            ExitCode::FAILURE
        }
    }
}

fn run(args: &[String]) -> Result<()> {
    let paths = Paths::from_env();
    // One app serves a state directory: asking first keeps a second launch quiet.
    if shipshit::ipc::raise_running(&paths) {
        return Ok(());
    }
    let source = Source::choose(args, std::env::var_os("SHIPSHIT_RELEASE").map(PathBuf::from), cli()?)?;
    let mut backend = Backend::launch(source.command()).context("can't start the shipshit backend")?;
    match backend.wait_ready(START_TIMEOUT) {
        Ok(()) => {}
        // Another launch won the race to the socket, so this one has nothing to show.
        Err(ReadyError::Exited(_)) if shipshit::ipc::connect(&paths).is_ok() => return Ok(()),
        Err(ReadyError::Exited(status)) => bail!("the shipshit backend stopped before it served ({status})"),
        Err(ReadyError::TimedOut) => {
            backend.stop(STOP_GRACE);
            bail!("the shipshit backend didn't start serving in {} seconds", START_TIMEOUT.as_secs());
        }
    }
    let port = backend.port();
    let url = backend.window_url().parse().context("the backend's address is not a URL")?;
    let token = backend.token().to_owned();
    let backend = Arc::new(Mutex::new(Some(backend)));
    let watched = backend.clone();
    let failed = Arc::new(AtomicBool::new(false));
    let watching_failed = failed.clone();

    let app = tauri::Builder::default()
        .setup(move |app| {
            WebviewWindowBuilder::new(app, "main", WebviewUrl::External(url))
                .title(WINDOW_TITLE)
                .inner_size(WINDOW_WIDTH, WINDOW_HEIGHT)
                .on_navigation(move |url| {
                    let ours = is_backend_page(url.as_str(), port);
                    if !ours {
                        open_in_browser(url.as_str());
                    }
                    ours
                })
                .on_new_window(|url, _features| {
                    open_in_browser(url.as_str());
                    NewWindowResponse::Deny
                })
                .build()?;

            // What the backend asks of the shell: raising the Window.
            let desktop: Arc<dyn Desktop> = Arc::new(AppDesktop { handle: app.handle().clone() });
            std::thread::spawn(move || {
                if let Err(error) = serve(&paths, &token, desktop) {
                    eprintln!("shipshit: the link to the backend ended: {error:#}");
                }
            });

            // The backend can end under the open Window, as when something kills it.
            let handle = app.handle().clone();
            std::thread::spawn(move || {
                loop {
                    std::thread::sleep(WATCH);
                    let gone = watched.lock().map_or(true, |mut b| b.as_mut().is_none_or(|b| b.exited().is_some()));
                    if gone {
                        watching_failed.store(true, Ordering::SeqCst);
                        handle.exit(1);
                        return;
                    }
                }
            });
            Ok(())
        })
        .build(tauri::generate_context!())
        .context("can't open the Window")?;

    app.run(move |_, event| {
        if let RunEvent::Exit = event
            && let Ok(mut slot) = backend.lock()
            && let Some(backend) = slot.take()
        {
            backend.stop(STOP_GRACE);
        }
    });
    if failed.load(Ordering::SeqCst) {
        bail!("the shipshit backend ended while the Window was open");
    }
    Ok(())
}

/// What the backend asks of the shell, done with the Window and the OS.
struct AppDesktop {
    handle: AppHandle,
}

impl Desktop for AppDesktop {
    fn show(&self, activation_token: Option<&str>) {
        let Some(window) = self.handle.get_webview_window("main") else { return };
        let token = activation_token.map(str::to_owned);
        // The webview may only be used on the main thread, which this is not.
        let _ = self.handle.run_on_main_thread(move || {
            // A launch's token lets a Wayland compositor allow the focus; Tauri takes none here.
            let _ = token;
            let _ = window.show();
            let _ = window.unminimize();
            let _ = window.set_focus();
        });
    }
}

/// The `shipshit` binary that serves the backend: the environment's, else the one beside this
/// shell, which is how both are installed.
fn cli() -> Result<PathBuf> {
    if let Some(path) = std::env::var_os(CLI_ENV) {
        return Ok(PathBuf::from(path));
    }
    let shell = current_exe().context("can't find the shipshit shell")?;
    Ok(shell.with_file_name("shipshit"))
}
