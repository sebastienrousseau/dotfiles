// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Beonux's own AI: a model on this computer, behind a Unix socket that only
//! the person can open. Nothing here listens on the network, and nothing here
//! turns the model on: that is the person's to do.
//!
//! [`talk`] is a small program of its own, so that an answer can be stopped
//! and a model that hangs never holds the screen. A line in is a request, or
//! `stop`; a line out is a piece of the answer.

use crate::environment::Environment;
use crate::json::Value;
use std::io::{BufRead, BufReader, ErrorKind, Read, Write};
use std::net::Shutdown;
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::thread::{self, JoinHandle};
use std::time::Duration;

/// The name of the agent, and the word that starts [`talk`].
pub const NAME: &str = "beonux";
/// What the person reads.
pub const TITLE: &str = "Beonux AI (on this computer)";
/// The program of Beonux that sets it up.
pub const PROGRAM: &str = "beonux-assist";
/// The line that ends the answer under way.
pub const STOP: &str = "stop";
/// The line that asks how much fits.
pub const ROOM: &str = "room";
/// The line after the last piece of an answer.
pub const END: &str = r#"{"end":true}"#;
/// What to do when it is not there.
pub const OFF: &str = "Beonux AI is off. Turn it on with: beonux-assist setup";
const SILENT: &str = "Beonux AI does not answer. See: systemctl --user status beonux-ai";

/// Where the model listens.
#[must_use]
pub fn socket(environment: &Environment) -> PathBuf {
    let run = environment.variable("XDG_RUNTIME_DIR").unwrap_or("/run");
    Path::new(run).join("beonux-ai/model.sock")
}

/// Whether the person has turned it on.
#[must_use]
pub fn is_on(environment: &Environment) -> bool {
    socket(environment).exists()
}

/// Carries the requests of `input` to the model at `socket`, and its answers
/// to what `output` opens, until `input` ends.
///
/// # Errors
///
/// What the system says when a line cannot be read or written.
pub fn talk<W: Write + Send + 'static>(
    socket: &Path,
    input: impl BufRead,
    output: impl Fn() -> W,
) -> std::io::Result<()> {
    let mut running: Option<(UnixStream, JoinHandle<()>)> = None;
    for line in input.lines() {
        let line = line?;
        if line == ROOM {
            // An older server does not say; then the usual counts.
            if let Some(room) = room(socket) {
                let mut out = output();
                writeln!(out, r#"{{"room":{room}}}"#)?;
                out.flush()?;
            }
            continue;
        }
        if let Some((stream, answer)) = running.take() {
            // It may have ended by itself; both are fine.
            let _ = stream.shutdown(Shutdown::Both);
            let _ = answer.join();
        }
        if line == STOP {
            continue;
        }
        match ask(socket, &line) {
            Ok((stream, from)) => {
                let mut to = output();
                let answer = thread::spawn(move || {
                    let _ = pass_on(from, &mut to);
                });
                running = Some((stream, answer));
            }
            Err(error) => {
                let off = error.kind() == ErrorKind::NotFound;
                let why = if off { OFF } else { SILENT };
                let mut out = output();
                writeln!(out, r#"{{"error":{{"message":"{why}"}}}}"#)?;
                writeln!(out, "{END}")?;
                out.flush()?;
            }
        }
    }
    Ok(())
}

/// How many tokens fit, as the model at `socket` says.
fn room(socket: &Path) -> Option<u64> {
    let mut stream = UnixStream::connect(socket).ok()?;
    stream.set_read_timeout(Some(Duration::from_secs(2))).ok()?;
    let request = b"GET /props HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n";
    stream.write_all(request).ok()?;
    let mut answer = Vec::new();
    pass_on(BufReader::new(stream), &mut answer).ok()?;
    let answer = String::from_utf8(answer).ok()?;
    let props = Value::parse(answer.lines().next()?)?;
    props.at("default_generation_settings.n_ctx").as_u64()
}

/// Sends `request` to the model: the stream, and what comes out of it. A model
/// that refuses may close before it has read everything; what it said counts.
fn ask(socket: &Path, request: &str) -> std::io::Result<(UnixStream, BufReader<UnixStream>)> {
    let mut stream = UnixStream::connect(socket)?;
    let mut from = BufReader::new(stream.try_clone()?);
    let head = "POST /v1/chat/completions HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n";
    let length = request.len();
    let sent = stream.write_all(
        format!(
            "{head}Content-Type: application/json\r\nContent-Length: {length}\r\n\r\n{request}"
        )
        .as_bytes(),
    );
    if let Err(error) = sent {
        if from.fill_buf().map_or(true, <[u8]>::is_empty) {
            return Err(error);
        }
    }
    Ok((stream, from))
}

/// Writes each piece of the answer in `from` as a line, and [`END`].
fn pass_on(mut from: BufReader<UnixStream>, out: &mut impl Write) -> std::io::Result<()> {
    let mut in_chunks = false;
    let mut line = String::new();
    while from.read_line(&mut line).is_ok_and(|n| n > 0) && line != "\r\n" {
        in_chunks |= line
            .to_ascii_lowercase()
            .starts_with("transfer-encoding: chunked");
        line.clear();
    }
    let body: Box<dyn Read> = if in_chunks {
        Box::new(Chunks { from, left: 0 })
    } else {
        Box::new(from)
    };
    // What cannot be read any more ends the answer.
    for line in BufReader::new(body).lines().map_while(Result::ok) {
        // An answer comes as events, a refusal as one document.
        let piece = line.strip_prefix("data: ").unwrap_or(&line);
        if piece.starts_with('{') {
            writeln!(out, "{piece}")?;
            out.flush()?;
        }
    }
    writeln!(out, "{END}")?;
    out.flush()
}

/// The body of an HTTP answer that comes in chunks, each after its size.
struct Chunks {
    from: BufReader<UnixStream>,
    left: u64,
}

impl Read for Chunks {
    fn read(&mut self, into: &mut [u8]) -> std::io::Result<usize> {
        while self.left == 0 {
            let mut size = String::new();
            if self.from.read_line(&mut size)? == 0 {
                return Ok(0);
            }
            // The line that ends the chunk before is empty.
            if size.trim().is_empty() {
                continue;
            }
            let digits = size.trim().split(';').next().unwrap_or_default();
            match u64::from_str_radix(digits, 16) {
                Ok(0) | Err(_) => return Ok(0),
                Ok(size) => self.left = size,
            }
        }
        let read = self.from.by_ref().take(self.left).read(into)?;
        self.left -= read as u64;
        // Cut off in the middle, there is no more to come.
        if read == 0 {
            self.left = 0;
        }
        Ok(read)
    }
}

#[cfg(test)]
mod tests;
