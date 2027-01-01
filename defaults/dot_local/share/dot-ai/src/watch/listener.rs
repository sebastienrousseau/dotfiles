// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The socket the hooks send to.

use crate::environment::{Environment, reason};
use std::fs::{self, DirBuilder, Permissions};
use std::io;
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::os::unix::net::UnixDatagram;
use std::path::{Path, PathBuf};
use std::process::{Child, Stdio};

/// Removes the socket once this process has ended, however it ends: the
/// shell's input closes then. Without `unsafe` no signal can be caught here.
/// The hooks look for the socket, and would start a program for nothing.
const CLEANER: &str = r#"trap "" HUP INT TERM; read -r _; rm -f -- "$1""#;

/// Why there is no listener.
#[derive(Debug, PartialEq, Eq)]
pub enum Refusal {
    /// Another one listens on this socket.
    Running(PathBuf),
    /// The socket cannot be made.
    Failed(String),
}

/// The socket, for as long as somebody listens.
#[derive(Debug)]
pub struct Listener {
    socket: UnixDatagram,
    path: PathBuf,
    cleaner: Option<Child>,
}

impl Listener {
    /// Makes the socket where the hooks look for it, for this user alone. One
    /// that a listener left behind is replaced.
    ///
    /// # Errors
    ///
    /// When somebody listens already, or the socket cannot be made.
    pub fn open(environment: &Environment) -> Result<Self, Refusal> {
        let failed = |why: String| Refusal::Failed(why);
        let runtime = environment
            .variable("XDG_RUNTIME_DIR")
            .or(environment.variable("TMPDIR"));
        let runtime = runtime
            .ok_or_else(|| failed("no runtime dir: set XDG_RUNTIME_DIR or TMPDIR".to_owned()))?;
        let folder: PathBuf = Path::new(runtime).join("dot").components().collect();
        Self::at(environment, folder.join("agent-events.sock"))
    }

    /// The same at `path`, in a folder for this user alone.
    ///
    /// # Errors
    ///
    /// When somebody listens already, or the socket cannot be made.
    pub fn at(environment: &Environment, path: PathBuf) -> Result<Self, Refusal> {
        let failed = |why: String| Refusal::Failed(why);
        let folder = path.parent().unwrap_or(Path::new("/"));
        make_private(folder)
            .map_err(|e| failed(format!("mkdir {}: {}", folder.display(), reason(&e))))?;
        if is_answered(&path) {
            return Err(Refusal::Running(path));
        }
        let _ = fs::remove_file(&path);
        let socket = bind(&path).map_err(|e| {
            failed(format!(
                "listen unixgram {}: {}",
                path.display(),
                reason(&e)
            ))
        })?;
        let cleaner = start_cleaner(environment, &path);
        Ok(Self {
            socket,
            path,
            cleaner,
        })
    }

    /// Where the socket is.
    #[must_use]
    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Waits for a datagram and puts it into `record`; its length.
    ///
    /// # Errors
    ///
    /// When the socket cannot be read.
    pub fn receive(&self, record: &mut [u8]) -> Result<usize, String> {
        // Nothing here catches a signal, so none can interrupt this.
        self.socket.recv(record).map_err(|e| reason(&e))
    }
}

impl Drop for Listener {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
        if let Some(cleaner) = &mut self.cleaner {
            drop(cleaner.stdin.take());
            let _ = cleaner.wait();
        }
    }
}

/// Makes the folder for this user alone. One that was there may let others in;
/// one that is another user's is refused by the system.
fn make_private(folder: &Path) -> io::Result<()> {
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(folder)?;
    fs::set_permissions(folder, Permissions::from_mode(0o700))
}

/// Whether something listens on the socket.
fn is_answered(path: &Path) -> bool {
    UnixDatagram::unbound()
        .and_then(|socket| socket.connect(path))
        .is_ok()
}

fn bind(path: &Path) -> io::Result<UnixDatagram> {
    let socket = UnixDatagram::bind(path)?;
    fs::set_permissions(path, Permissions::from_mode(0o600))?;
    Ok(socket)
}

fn start_cleaner(environment: &Environment, path: &Path) -> Option<Child> {
    let mut shell = environment.program("sh").ok()?;
    shell
        .args(["-c", CLEANER, "dot-ai-watch-cleaner"])
        .arg(path);
    shell
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .ok()
}
