//! Where the backend and the shell are, besides the ones a developer names in the environment:
//! inside the macOS bundle, or embedded in the Linux binary (ADR 0001).

use std::path::PathBuf;

use shipshit::Paths;
use shipshit::backend_start::{RELEASE_BINARY, current_exe};
use shipshit::payload::Unpacked;

/// The backend's release in the bundle this binary is in (`Shipshit.app/Contents/Resources/backend`),
/// if it is in one.
pub(crate) fn bundled_release() -> Option<PathBuf> {
    let exe = current_exe().ok()?;
    let release = exe.parent()?.parent()?.join("Resources/backend");
    release.join(RELEASE_BINARY).is_file().then_some(release)
}

/// A binary built without a payload (a developer's, or macOS's) has none.
pub(crate) fn unpacked(_paths: &Paths) -> anyhow::Result<Option<Unpacked>> {
    Ok(None)
}
