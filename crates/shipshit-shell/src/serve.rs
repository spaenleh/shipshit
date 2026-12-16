//! Doing what the backend asks of the shell: raising the Window.

use std::sync::Arc;

use shipshit::Paths;

use crate::link::{Link, LinkError, Request};

/// What only the desktop can do, which the shell's `main` implements with the Window and the OS.
pub trait Desktop: Send + Sync + 'static {
    /// Brings the Window up, focused; `activation_token` is the XDG activation token of the launch
    /// that asked, which lets a Wayland compositor allow the focus.
    fn show(&self, activation_token: Option<&str>);
}

/// Attaches to the backend of `paths` and does what it asks until it hangs up.
pub fn serve(paths: &Paths, token: &str, desktop: Arc<dyn Desktop>) -> Result<(), LinkError> {
    let mut link = Link::attach(paths, token)?;
    while let Some(request) = link.next_request()? {
        match request {
            Request::Show { activation_token } => desktop.show(activation_token.as_deref()),
        }
    }
    Ok(())
}
