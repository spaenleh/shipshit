//! The one setting the Rust side reads from shipshit's config file.

use std::path::{Path, PathBuf};

use serde::Deserialize;

/// The settings the shell reads. The config file holds more, which the backend validates and
/// this ignores; keys missing from it keep their defaults.
#[derive(Clone, Debug, PartialEq, Eq, Deserialize)]
#[serde(default)]
pub struct Settings {
    /// Whether the app looks for a newer release of shipshit, at launch and then daily, and
    /// offers it (ADR 0003). CLI calls never look.
    pub check_for_updates: bool,
}

impl Default for Settings {
    fn default() -> Self {
        Settings { check_for_updates: true }
    }
}

/// Why the config file couldn't be read.
#[derive(Debug, thiserror::Error)]
pub enum SettingsError {
    #[error("can't read {path}: {source}")]
    Read { path: PathBuf, source: std::io::Error },
    #[error("{path} is not a valid shipshit config: {source}")]
    Parse { path: PathBuf, source: Box<toml::de::Error> },
}

impl Settings {
    /// The config file: `SHIPSHIT_CONFIG`, else `config.toml` in the state directory, where the
    /// backend reads the tokens pasted for a host from too.
    pub fn file(paths: &crate::Paths) -> PathBuf {
        std::env::var_os("SHIPSHIT_CONFIG").map_or_else(|| paths.state.join("config.toml"), PathBuf::from)
    }

    /// Reads the settings from the TOML file at `path`; defaults when there is no such file.
    pub fn load(path: &Path) -> Result<Settings, SettingsError> {
        let text = match std::fs::read_to_string(path) {
            Ok(text) => text,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(Settings::default()),
            Err(source) => return Err(SettingsError::Read { path: path.to_owned(), source }),
        };
        toml::from_str(&text).map_err(|source| SettingsError::Parse { path: path.to_owned(), source: Box::new(source) })
    }
}
