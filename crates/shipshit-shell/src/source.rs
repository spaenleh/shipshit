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
    /// The `shipshit` binary, which finds the backend (in the bundle, embedded in itself, or named
    /// in `SHIPSHIT_BACKEND`) and runs it headless. What an installed app does.
    Cli(PathBuf),
}

/// Why no backend could be chosen.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum SourceError {
    #[error("can't find the shipshit binary beside the shell, at {0} (or name one in SHIPSHIT_CLI)")]
    NoCli(PathBuf),
    #[error("{0} is not a release: it has no {RELEASE_SCRIPT}")]
    NotARelease(PathBuf),
    #[error("{0} is not the backend directory: it has no mix.exs")]
    NotTheBackend(PathBuf),
}

impl Source {
    /// Chooses from the command line (`--dev <dir>`), `release` (the value of `SHIPSHIT_RELEASE`)
    /// and `cli` (the `shipshit` binary: `SHIPSHIT_CLI`, else the one beside the shell). A
    /// developer's override wins; otherwise the CLI starts the backend it carries.
    pub fn choose(args: &[String], release: Option<PathBuf>, cli: PathBuf) -> Result<Source, SourceError> {
        let dev = args.iter().position(|arg| arg == "--dev").and_then(|at| args.get(at + 1));
        let source = match (dev, release) {
            (Some(dir), _) => Source::Dev(PathBuf::from(dir)),
            (None, Some(dir)) => Source::Release(dir),
            (None, None) => Source::Cli(cli),
        };
        source.check()?;
        Ok(source)
    }

    fn check(&self) -> Result<(), SourceError> {
        match self {
            Source::Release(dir) if !dir.join(RELEASE_SCRIPT).is_file() => Err(SourceError::NotARelease(dir.clone())),
            Source::Dev(dir) if !dir.join("mix.exs").is_file() => Err(SourceError::NotTheBackend(dir.clone())),
            Source::Cli(cli) if !cli.is_file() => Err(SourceError::NoCli(cli.clone())),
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
            Source::Cli(cli) => {
                let mut command = Command::new(cli);
                command.args(["app", "--headless"]);
                command
            }
        }
    }

    /// The directory or binary the backend comes from.
    pub fn path(&self) -> &Path {
        match self {
            Source::Release(path) | Source::Dev(path) | Source::Cli(path) => path,
        }
    }
}
