//! Where the backend comes from: a locally built `mix release`, or, for development, the
//! backend's source tree run with `mix phx.server`. Embedding the release in the binary is not
//! part of the first version (README.md).

use std::path::{Path, PathBuf};
use std::process::Command;

use thiserror::Error;

/// The release's own start script, relative to the release directory.
const RELEASE_SCRIPT: &str = "bin/shipshit";

/// How to start the backend.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Source {
    /// A `mix release` directory, started with `bin/shipshit start`.
    Release(PathBuf),
    /// The `backend/` directory of a checkout, started with `mix phx.server` in dev mode.
    Dev(PathBuf),
}

/// Why no backend could be chosen.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum SourceError {
    #[error(
        "no backend to start: build one with `cd backend && MIX_ENV=prod mix assets.deploy && MIX_ENV=prod mix release` \
         and set SHIPSHIT_RELEASE to backend/_build/prod/rel/shipshit, or run with --dev <backend directory>"
    )]
    NoneChosen,
    #[error("{0} is not a release: it has no {RELEASE_SCRIPT}")]
    NotARelease(PathBuf),
    #[error("{0} is not the backend directory: it has no mix.exs")]
    NotTheBackend(PathBuf),
}

impl Source {
    /// Chooses from the command line (`--dev <dir>`) and `release` (the value of `SHIPSHIT_RELEASE`).
    pub fn choose(args: &[String], release: Option<PathBuf>) -> Result<Source, SourceError> {
        let dev = args.iter().position(|arg| arg == "--dev").and_then(|at| args.get(at + 1));
        let source = match (dev, release) {
            (Some(dir), _) => Source::Dev(PathBuf::from(dir)),
            (None, Some(dir)) => Source::Release(dir),
            (None, None) => return Err(SourceError::NoneChosen),
        };
        source.check()?;
        Ok(source)
    }

    fn check(&self) -> Result<(), SourceError> {
        match self {
            Source::Release(dir) if !dir.join(RELEASE_SCRIPT).is_file() => Err(SourceError::NotARelease(dir.clone())),
            Source::Dev(dir) if !dir.join("mix.exs").is_file() => Err(SourceError::NotTheBackend(dir.clone())),
            _ => Ok(()),
        }
    }

    /// The command that runs the backend, in the foreground, as the shell's child.
    pub fn command(&self) -> Command {
        match self {
            Source::Release(dir) => {
                let mut command = Command::new(dir.join(RELEASE_SCRIPT));
                command.arg("start").current_dir(dir);
                command
            }
            Source::Dev(dir) => {
                let mut command = Command::new("mix");
                command.arg("phx.server").env("MIX_ENV", "dev").current_dir(dir);
                command
            }
        }
    }

    /// The directory the backend runs from.
    pub fn dir(&self) -> &Path {
        match self {
            Source::Release(dir) | Source::Dev(dir) => dir,
        }
    }
}
