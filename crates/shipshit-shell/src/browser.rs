//! Links that leave the app (GitLab, ClickUp) open in the user's browser, never in the Window:
//! the Window shows only the backend's own pages.

use std::process::Command;

/// Whether `url` is a page of the backend serving on `port`, which the Window may show.
pub fn is_backend_page(url: &str, port: u16) -> bool {
    url.strip_prefix(&format!("http://127.0.0.1:{port}"))
        .is_some_and(|rest| rest.is_empty() || rest.starts_with(['/', '?', '#']))
}

/// Opens `url` in the default browser, if it is an http(s) address. A failure to open is only
/// reported on stderr: there is nothing else the Window can do about it.
pub fn open_in_browser(url: &str) {
    if !(url.starts_with("https://") || url.starts_with("http://")) {
        return;
    }
    let program = if cfg!(target_os = "macos") { "open" } else { "xdg-open" };
    if let Err(error) = Command::new(program).arg(url).spawn() {
        eprintln!("shipshit: can't open {url} in the browser: {error}");
    }
}
