// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Tells the others how an agent of `dot ai` is: `dot ai status`, the bar of
//! tmux and the notification read the same record from every AI CLI, as
//! `dot cli hook run` writes it. Never what was said.

use super::Event;
use crate::calendar::rfc3339;
use crate::environment::Environment;
use crate::json::Value;
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::os::unix::net::UnixDatagram;
use std::path::PathBuf;

/// Where the records go; the default is nowhere.
#[derive(Debug, Clone, Default)]
pub struct Board {
    /// The folder with the last record of each session.
    pub folder: PathBuf,
    /// The socket of who listens now.
    pub socket: Option<PathBuf>,
}

impl Board {
    /// The one of this computer.
    #[must_use]
    pub fn of(environment: &Environment) -> Self {
        let runtime = ["XDG_RUNTIME_DIR", "TMPDIR"].into_iter();
        let runtime = runtime.filter_map(|name| environment.variable(name));
        Self {
            folder: environment
                .folder("XDG_STATE_HOME", ".local/state")
                .join("dot/cli/agents"),
            socket: runtime
                .map(PathBuf::from)
                .find(|path| path.is_absolute())
                .map(|path| path.join("dot/agent-events.sock")),
        }
    }

    /// Says how a session is. An agent works without it, so nothing is said
    /// when it cannot be written.
    pub fn tell(&self, event: &Event) {
        if !self.folder.is_absolute() || !event.has_plain_names() {
            return;
        }
        let record = Value::object([
            ("schema", "cli/agent-event.v1".into()),
            ("time", rfc3339(event.second, 0).as_str().into()),
            ("agent", event.agent.as_str().into()),
            ("session", event.session.as_str().into()),
            ("state", event.state.as_str().into()),
            ("event", event.event.as_str().into()),
            ("cwd", event.folder.as_str().into()),
        ])
        .to_string();
        let _ = self.write(event, &record);
        if let Some(path) = &self.socket {
            let _ = UnixDatagram::unbound().and_then(|socket| {
                socket.set_nonblocking(true)?;
                socket.send_to(record.as_bytes(), path)
            });
        }
    }

    /// Puts the record in the place of the last one, whole or not at all.
    fn write(&self, event: &Event, record: &str) -> io::Result<()> {
        let folder = self.folder.join(&event.agent);
        DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(&folder)?;
        let name = format!("{}.json", event.session);
        let new = folder.join(format!("{name}.{}", std::process::id()));
        let mut file = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&new)?;
        let written = writeln!(file, "{record}").and_then(|()| fs::rename(&new, folder.join(name)));
        written.inspect_err(|_| _ = fs::remove_file(&new))
    }
}
