//! The payload: the backend's release and the shell, which a release of shipshit embeds in the
//! binary and unpacks on first run (ADR 0001).

use std::path::PathBuf;

/// An unpacked payload: a directory holding `backend/` (the release) and `shipshit-shell`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Unpacked {
    dir: PathBuf,
}

impl Unpacked {
    /// The payload unpacked into `dir`.
    pub fn at(dir: impl Into<PathBuf>) -> Self {
        Unpacked { dir: dir.into() }
    }

    /// The directory of the backend's release.
    pub fn release(&self) -> PathBuf {
        self.dir.join("backend")
    }

    /// The Tauri shell's binary.
    pub fn shell(&self) -> PathBuf {
        self.dir.join("shipshit-shell")
    }
}
