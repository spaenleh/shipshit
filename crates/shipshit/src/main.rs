//! `shipshit`: the app, and the CLI agents call to ask what blocks what (ADR 0002).
//!
//! With no arguments it opens the app. With a subcommand it is a fast client that talks
//! line-JSON to the backend over a local socket, starting the app first if none runs.

#![warn(clippy::unwrap_used)] // Tests may unwrap; production code may not (CODING_STANDARDS.md).

mod backend;
mod embedded;
mod launch;
mod window;

use std::process::ExitCode;

use anyhow::{Context, Result};
use clap::{Parser, Subcommand};

use shipshit::backend_start::current_exe;
use shipshit::ipc::{self, ErrorCode, Request};
use shipshit::update::{Releases, Updater};
use shipshit::{Paths, render};

/// What `--help` tells an agent, after the commands.
const AGENT_HELP: &str = "\
For agents: these commands answer what blocks what among the open merge requests of a GitLab group.
They talk to the one running Shipshit app, and start it if none runs (SHIPSHIT_HEADLESS=1 starts it
without a Window; SHIPSHIT_NO_LAUNCH=1 never starts it).

Ids are `<repo>!<number>` (`backend!34`); a base branch is `<repo>:<branch>`. Every command prints
text for reading, or with --json what the app answered, whose keys are stable: new ones are added,
none renamed (see `skills/shipshit/SKILL.md`).

Typical use:
  shipshit refresh          fetch the group from GitLab again (data is as of the last refresh)
  shipshit first            what to merge first, and who has to act on it
  shipshit moves --person U what a person can do now
  shipshit show backend!34  why one merge request is blocked, and what it blocks

Errors go to stderr with a non-zero exit status.";

#[derive(Parser)]
#[command(name = "shipshit", version, about = "The dependency map of a GitLab group's open merge requests", after_help = AGENT_HELP)]
struct Cli {
    #[command(subcommand)]
    command: Option<Command>,
}

#[derive(Subcommand)]
enum Command {
    /// Updates shipshit to the newest release, in place: the newest stable one, or with a
    /// pre-release installed the newest of any. Tells the running app, which then offers a
    /// restart into it. Exits 0 when it updated or was already up to date, 1 on error
    Update,
    /// Prints the guide for agents (the same as skills/shipshit/SKILL.md)
    AgentHelp,
    /// Opens the app: the Window, or with --headless only what the CLI needs
    App {
        /// Serve the CLI with no Window (and no pages)
        #[arg(long)]
        headless: bool,
    },
    /// Prints the whole snapshot: every merge request, base branch and dependency
    Map {
        /// Print what the app answered, as JSON
        #[arg(long)]
        json: bool,
    },
    /// Prints the merge requests to merge first: those that wait for nothing and hold others back
    First {
        /// Print what the app answered, as JSON
        #[arg(long)]
        json: bool,
    },
    /// Prints whose move it is: per person, what they can do now
    Moves {
        /// Only this person (a GitLab username)
        #[arg(long)]
        person: Option<String>,
        /// Print what the app answered, as JSON
        #[arg(long)]
        json: bool,
    },
    /// Prints one merge request: its state, what has to merge first, what waits for it, and what its description says
    Show {
        /// The id, such as `backend!34`, or a base branch such as `backend:no-ticket/lane3-base`
        id: String,
        /// Print what the app answered, as JSON
        #[arg(long)]
        json: bool,
    },
    /// Fetches the watched group from GitLab again and replaces the snapshot
    Refresh {
        /// Print what the app answered, as JSON
        #[arg(long)]
        json: bool,
    },
    /// Chooses the group to watch, and fetches it
    Watch {
        /// The GitLab host, such as `gitlab.com`
        host: String,
        /// The path of the group, such as `my-team/my-project`
        group: String,
        /// Don't fetch it yet
        #[arg(long)]
        no_refresh: bool,
        /// Print what the app answered, as JSON
        #[arg(long)]
        json: bool,
    },
}

/// The agent skill, without its front matter.
fn agent_help() -> &'static str {
    const SKILL: &str = include_str!("../../../skills/shipshit/SKILL.md");
    SKILL.strip_prefix("---\n").and_then(|rest| rest.split_once("\n---\n")).map_or(SKILL, |(_, body)| body.trim_start())
}

fn main() -> ExitCode {
    match run(Cli::parse()) {
        Ok(code) => code,
        Err(error) => {
            eprintln!("shipshit: {error:#}");
            ExitCode::FAILURE
        }
    }
}

fn run(cli: Cli) -> Result<ExitCode> {
    let paths = Paths::from_env();
    match cli.command {
        None => backend::run(&paths, false),
        Some(Command::Update) => update(&paths),
        Some(Command::AgentHelp) => {
            print!("{}", agent_help());
            Ok(ExitCode::SUCCESS)
        }
        Some(Command::App { headless }) => backend::run(&paths, headless),
        Some(Command::Map { json }) => ask(&paths, Request::Map, json, render::map),
        Some(Command::First { json }) => ask(&paths, Request::First, json, render::first),
        Some(Command::Moves { person, json }) => ask(&paths, Request::Moves { person }, json, render::moves),
        Some(Command::Show { id, json }) => ask(&paths, Request::Mr { id }, json, render::show),
        Some(Command::Refresh { json }) => ask(&paths, Request::Refresh, json, render::group),
        Some(Command::Watch { host, group, no_refresh, json }) => {
            let chosen = ask(&paths, Request::Watch { host, path: group }, json && no_refresh, render::group)?;
            if no_refresh {
                return Ok(chosen);
            }
            ask(&paths, Request::Refresh, json, render::group)
        }
    }
}

/// Sends `request` to the app (launching it if need be), prints the answer and returns the exit
/// code. An error the app answered is worded for the person who reads it, with what to do next.
fn ask(paths: &Paths, request: Request, json: bool, text: fn(&serde_json::Value) -> String) -> Result<ExitCode> {
    let connection = launch::connect_or_launch(paths)?;
    let answer = connection.call(request).map_err(|error| match &error {
        shipshit::ipc::ClientError::App(reply) => anyhow::anyhow!("{}", hint(reply.code, &reply.message)),
        _ => anyhow::Error::new(error),
    })?;
    if json {
        println!("{}", serde_json::to_string_pretty(&answer).context("can't print the answer")?);
    } else {
        print!("{}", text(&answer));
    }
    Ok(ExitCode::SUCCESS)
}

/// What the app said, and what to run when that helps.
fn hint(code: ErrorCode, message: &str) -> String {
    match code {
        ErrorCode::NoAccess => format!("{message}; open Settings in the app to save a token, or set GITLAB_TOKEN"),
        _ => message.to_owned(),
    }
}

/// `update`: installs the newest release this install is offered, then tells the running app, if
/// any. This binary is the old one, so it speaks the running app's protocol.
fn update(paths: &Paths) -> Result<ExitCode> {
    let exe = current_exe().context("can't find the shipshit binary")?;
    let updater = Updater::new(Releases::from_env(), exe);
    let running = updater.running().clone();
    let Some(release) = updater.newer().context("can't look for a newer release of shipshit")? else {
        println!("shipshit {running} is up to date");
        return Ok(ExitCode::SUCCESS);
    };
    updater.install(&release).with_context(|| format!("can't update shipshit to {}", release.version))?;
    let version = &release.version;
    // Never launches the app: only one already running needs telling.
    match ipc::connect(paths) {
        Ok(app) => {
            // Best-effort: an app too old to understand still runs the old binary until restarted.
            let _ = app.call(Request::UpdateInstalled { version: version.to_string() });
            println!("updated shipshit {running} -> {version}; restart the app to use it");
        }
        Err(_) => println!("updated shipshit {running} -> {version}"),
    }
    Ok(ExitCode::SUCCESS)
}
