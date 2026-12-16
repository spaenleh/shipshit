//! The CLI's end of the local channel: one connection to the running app per request.

use std::io::{self, BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;

use serde_json::Value;

use super::proto::{Envelope, ErrorCode, ErrorReply, Reply, Request, VERSION};
use crate::Paths;

/// Why a request to the running app failed.
#[derive(Debug, thiserror::Error)]
pub enum ClientError {
    #[error("lost the connection to shipshit: {0}")]
    Io(#[from] io::Error),
    /// The app closed the connection before answering: it restarted, or quit.
    #[error("the shipshit app restarted (or quit) before it answered; run the command again")]
    AppGone,
    #[error("shipshit sent a reply this CLI doesn't understand: {0}")]
    Protocol(String),
    #[error(transparent)]
    App(#[from] ErrorReply),
}

/// An error on the connection to the app: the app closing it is [`ClientError::AppGone`].
fn on_socket(error: io::Error) -> ClientError {
    match error.kind() {
        io::ErrorKind::UnexpectedEof | io::ErrorKind::ConnectionReset | io::ErrorKind::BrokenPipe => {
            ClientError::AppGone
        }
        _ => ClientError::Io(error),
    }
}

/// Connects to the running app. `NotFound` or `ConnectionRefused` mean no app is running.
pub fn connect(paths: &Paths) -> io::Result<Connection> {
    Ok(Connection { stream: UnixStream::connect(paths.socket())? })
}

/// The environment variable a launcher from the desktop sets to let the app it starts take the
/// focus (XDG activation).
const ACTIVATION_TOKEN_ENV: &str = "XDG_ACTIVATION_TOKEN";

/// Launching the app while it runs: asks the running app to raise its Window, with this launch's
/// activation token. Returns whether an app is running, which has nothing more to do.
pub fn raise_running(paths: &Paths) -> bool {
    let Ok(connection) = connect(paths) else { return false };
    // The app is there even when it can't raise anything (a headless one has no Window).
    let _ = connection.call(Request::Show { activation_token: std::env::var(ACTIVATION_TOKEN_ENV).ok() });
    true
}

/// One connection to the running app, used for exactly one request.
pub struct Connection {
    stream: UnixStream,
}

impl Connection {
    /// Sends `request` and returns what the app answered with, as JSON.
    pub fn call(mut self, request: Request) -> Result<Value, ClientError> {
        let mut line = serde_json::to_string(&Envelope::new(request)).expect("requests serialise");
        line.push('\n');
        self.stream.write_all(line.as_bytes()).map_err(on_socket)?;
        read_reply(&mut BufReader::new(&self.stream))
    }
}

/// Reads one reply line.
fn read_reply(reader: &mut impl BufRead) -> Result<Value, ClientError> {
    let mut reply = String::new();
    reader.read_line(&mut reply).map_err(on_socket)?;
    if reply.is_empty() {
        return Err(ClientError::AppGone);
    }
    let reply: Envelope<Reply> = serde_json::from_str(&reply).map_err(|e| ClientError::Protocol(e.to_string()))?;
    if reply.v != VERSION {
        return Err(ErrorReply::new(
            ErrorCode::Version,
            format!("the running shipshit speaks protocol {}, this CLI {VERSION}; restart shipshit", reply.v),
        )
        .into());
    }
    match reply.body {
        Reply::Ok(value) => Ok(value),
        Reply::Err(error) => Err(error.into()),
    }
}
