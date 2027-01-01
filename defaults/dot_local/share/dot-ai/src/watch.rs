// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `dot ai status --watch`: follows the agents' sessions.
//!
//! Each agent's hook (`dot cli hook run`) writes the session's last state to
//! `$XDG_STATE_HOME/dot/cli/agents/<agent>/<session>.json` and, when a socket
//! of this user's listens at `<runtime>/dot/agent-events.sock`, sends the
//! same `agent-event.v1` record there as a datagram. `watch` owns that
//! socket: it keeps the table of sessions (begun from the state files),
//! prints each change of state, and posts a desktop notification when a
//! session becomes blocked, at most once per session every 30 s. The hook
//! never starts it: without a listener, the state files alone carry the
//! state.

mod board;
mod event;
mod listener;

pub use board::Board;
pub use event::{Event, live_events};
pub use listener::{Listener, Refusal};

use crate::calendar::clock_text;
use crate::environment::{Environment, reason};
use crate::sanitise::one_line;
use std::collections::HashMap;
use std::io::Write;
use std::process::Stdio;
use std::thread;

/// The least time between two notifications of a session, in seconds.
const QUIET: i64 = 30;

/// The longest record that is read.
const MAX_RECORD: usize = 64 << 10;

/// Each session's last event, and when it last had a notification.
#[derive(Debug, Default)]
struct Table {
    sessions: HashMap<String, Event>,
    notified: HashMap<String, i64>,
}

impl Table {
    /// Takes an event in; `true` when it changes the session's state. A
    /// session that is gone leaves the table.
    fn apply(&mut self, event: Event) -> bool {
        let key = event.key();
        let state = event.state.clone();
        let before = if state == "gone" {
            self.notified.remove(&key);
            self.sessions.remove(&key)
        } else {
            self.sessions.insert(key, event)
        };
        before.is_none_or(|before| before.state != state)
    }

    /// Whether a session that became blocked `now` gets a notification.
    fn is_due(&mut self, key: String, now: i64) -> bool {
        if self
            .notified
            .get(&key)
            .is_some_and(|last| now - last < QUIET)
        {
            return false;
        }
        self.notified.insert(key, now);
        true
    }
}

/// What a blocked session waits for.
fn awaited(event: &str) -> &'static str {
    if event == "PermissionRequest" {
        "waiting for permission"
    } else {
        "waiting for you"
    }
}

/// Turns records into changes of the table, lines and notifications.
struct Watcher<'a> {
    table: Table,
    environment: &'a Environment,
    notify: &'a dyn Fn(String, String),
}

impl Watcher<'_> {
    /// Takes one datagram; the line to print, if it changes a state. What is
    /// no record is dropped.
    fn receive(&mut self, record: &[u8]) -> Option<String> {
        let event = Event::parse(record)?;
        let now = self.environment.now_seconds();
        let project = one_line(event.project());
        let (key, agent, state) = (event.key(), event.agent.clone(), event.state.clone());
        let (waits, session) = (awaited(&event.event), event.session.clone());
        if !self.table.apply(event) {
            return None;
        }
        if state == "blocked" && self.table.is_due(key, now) {
            (self.notify)(
                format!("dot ai: {agent} is blocked"),
                format!("{project}: {waits}"),
            );
        }
        let time = clock_text(now + self.environment.zone().offset(now));
        Some(format!(
            "{time} {agent:<8} {state:<8} {project}  {session}\n"
        ))
    }
}

/// Follows the sessions until the process is stopped, and writes each change
/// to `out`.
///
/// # Errors
///
/// When there is no place for the socket, or it cannot be made or read.
pub fn run(environment: &Environment, out: &mut dyn Write) -> Result<(), String> {
    let listener = match Listener::open(environment) {
        Ok(listener) => listener,
        Err(Refusal::Running(socket)) => {
            let line = format!(
                "dot ai status --watch: already running on {}\n",
                socket.display()
            );
            return say(out, &line);
        }
        Err(Refusal::Failed(why)) => return Err(why),
    };
    let notify = |title, body| post(environment, title, body);
    let mut watcher = Watcher {
        table: Table::default(),
        environment,
        notify: &notify,
    };
    for event in live_events(environment) {
        watcher.table.apply(event);
    }
    let count = watcher.table.sessions.len();
    let socket = listener.path().display();
    say(
        out,
        &format!("dot ai status --watch: {count} session(s), listening on {socket}\n"),
    )?;
    let mut record = vec![0; MAX_RECORD];
    loop {
        let len = listener.receive(&mut record)?;
        if let Some(line) = watcher.receive(&record[..len]) {
            say(out, &line)?;
        }
    }
}

/// Writes at once: the reader follows the lines as they come.
fn say(out: &mut dyn Write, line: &str) -> Result<(), String> {
    out.write_all(line.as_bytes())
        .and_then(|()| out.flush())
        .map_err(|e| reason(&e))
}

fn escaped(text: &str) -> String {
    let text = text.replace('&', "&amp;");
    text.replace('<', "&lt;").replace('>', "&gt;")
}

/// The program that posts a notification, and its words.
fn notifier(is_mac: bool, title: String, body: String) -> (&'static str, Vec<String>) {
    if is_mac {
        // The text goes in as arguments: AppleScript would read a quote or an
        // escape inside its source.
        let show = "display notification (item 2 of argv) with title (item 1 of argv)";
        let script = ["-e", "on run argv", "-e", show, "-e", "end run", "--"];
        let words = script.map(str::to_owned).into_iter();
        return ("osascript", words.chain([title, body]).collect());
    }
    // A desktop reads marks in the body; a name must not bring its own.
    ("notify-send", vec!["--".to_owned(), title, escaped(&body)])
}

/// Posts a desktop notification and does not wait for it.
fn post(environment: &Environment, title: String, body: String) {
    let (name, words) = notifier(cfg!(target_os = "macos"), title, body);
    let Ok(mut notifier) = environment.program(name) else {
        return;
    };
    notifier
        .args(words)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    // The thread waits for it, so that none stays behind as a zombie.
    thread::spawn(move || notifier.status());
}

#[cfg(test)]
mod tests;
