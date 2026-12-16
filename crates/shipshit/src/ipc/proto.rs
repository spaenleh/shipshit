//! The wire format: one JSON object per line, one request per connection, each answered by
//! exactly one reply. The backend serves it (`Shipshit.Socket`).
//!
//! ```jsonc
//! {"v":1,"op":"moves","person":"ann"}          // client -> app; options optional
//! {"v":1,"ok":{"people":[...]}}                // app -> client
//! {"v":1,"err":{"code":"no_group","message":"..."}}
//! ```

use serde::{Deserialize, Serialize};

/// Bumped on any incompatible change, so a newer CLI can tell an older running app apart.
pub const VERSION: u32 = 1;

/// What a CLI call asks of the running app.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub enum Request {
    /// The whole snapshot of the watched Group.
    Map,
    /// The Merge Requests to merge first.
    First,
    /// Whose move it is, or one person's.
    Moves {
        #[serde(skip_serializing_if = "Option::is_none")]
        person: Option<String>,
    },
    /// One Merge Request or Base Branch, by id (`backend!34`).
    Mr { id: String },
    /// Fetches the Group from GitLab again.
    Refresh,
    /// Chooses the Group to watch.
    Watch { host: String, path: String },
    /// Launching the app again while it runs: bring its window up, activated with the launch's
    /// XDG activation token if it has one. Replies `{}` at once.
    Show {
        #[serde(skip_serializing_if = "Option::is_none")]
        activation_token: Option<String>,
    },
    /// The shell found a newer Release than this install. Replies `{}` at once.
    UpdateAvailable { version: String },
    /// `shipshit update`, or the shell, installed `version` (such as `0.1.0`) over the running app's
    /// install: its update notice offers Restart. Replies `{}` at once.
    UpdateInstalled { version: String },
    /// Installing the Update failed, for this reason. Replies `{}` at once.
    UpdateFailed { message: String },
}

/// The app's answer to a request: `ok` with what the request returns, or `err`.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum Reply {
    Ok(serde_json::Value),
    Err(ErrorReply),
}

/// Why the app refused or failed a request.
#[derive(Clone, Debug, PartialEq, Eq, Deserialize, thiserror::Error)]
#[error("{message}")]
pub struct ErrorReply {
    pub code: ErrorCode,
    pub message: String,
}

/// The kind of an [`ErrorReply`], for the CLI to act on: every code the backend sends.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ErrorCode {
    /// The client and the running app speak different protocol versions.
    Version,
    /// The request couldn't be parsed.
    BadRequest,
    /// The app refused or failed the request.
    Failed,
    /// No Group is watched yet.
    NoGroup,
    /// GitLab refused every token, or there is none.
    NoAccess,
    /// No Merge Request or Base Branch has that id.
    NotFound,
    /// The request is not for this caller: a shell link from something that isn't the shell of
    /// this launch.
    Forbidden,
    /// A shell is already attached.
    Busy,
}

impl ErrorReply {
    pub(crate) fn new(code: ErrorCode, message: impl Into<String>) -> Self {
        ErrorReply { code, message: message.into() }
    }
}

/// A request or reply with the protocol version alongside.
#[derive(Debug, Serialize, Deserialize)]
pub(crate) struct Envelope<T> {
    pub(crate) v: u32,
    #[serde(flatten)]
    pub(crate) body: T,
}

impl<T> Envelope<T> {
    pub(crate) fn new(body: T) -> Self {
        Envelope { v: VERSION, body }
    }
}
