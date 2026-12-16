//! What the `shipshit` binary and the Tauri shell share, and what tests reach without running
//! them (ADR 0001, ADR 0002): where shipshit keeps its files and the line-JSON protocol the
//! backend serves on its socket.

#![warn(clippy::unwrap_used)] // Tests may unwrap; production code may not (CODING_STANDARDS.md).

pub mod backend_start;
pub mod ipc;
mod paths;
pub mod payload;
pub mod render;
mod settings;
pub mod update;

pub use paths::Paths;
pub use settings::{Settings, SettingsError};
