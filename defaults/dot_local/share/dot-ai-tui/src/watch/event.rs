// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! One `agent-event.v1` record (`schemas/cli/agent-event.v1.schema.json`),
//! and the state files that hold the last one of each session.

use crate::calendar::moment;
use crate::environment::Environment;
use crate::reader::Reader;
use crate::runlog::is_agent_name;
use std::fs;
use std::path::{Path, PathBuf};

/// A session silent for longer is taken for gone.
const LIVE: i64 = 24 * 3600;

/// What a hook said of a session.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Event {
    /// The agent, such as `codex`.
    pub agent: String,
    /// The session's id.
    pub session: String,
    /// `running`, `blocked`, `idle`, `error` or `gone`.
    pub state: String,
    /// The hook's event, such as `PreToolUse`.
    pub event: String,
    /// The folder the session is in.
    pub folder: String,
    /// When, in seconds since 1970.
    pub second: i64,
}

impl Event {
    /// Reads a record; `None` when it is not one. Anything can be sent to the
    /// socket, so each part is checked.
    #[must_use]
    pub fn parse(record: &[u8]) -> Option<Self> {
        let mut out = Self::default();
        let (mut schema, mut time) = (String::new(), String::new());
        let whole = Reader::document(record, |r, name| {
            let to = match name.to_ascii_lowercase().as_str() {
                "schema" => &mut schema,
                "time" => &mut time,
                other => match out.member(other) {
                    Some(to) => to,
                    None => return r.skip().map(|_| ()),
                },
            };
            r.string_into(to)
        });
        out.second = moment(&time)?;
        let is_event = whole && schema == "cli/agent-event.v1" && out.has_plain_names();
        is_event.then_some(out)
    }

    /// The part of a record that is called `name`.
    fn member(&mut self, name: &str) -> Option<&mut String> {
        Some(match name {
            "agent" => &mut self.agent,
            "session" => &mut self.session,
            "state" => &mut self.state,
            "event" => &mut self.event,
            "cwd" => &mut self.folder,
            _ => return None,
        })
    }

    /// The agent and the session are plain names, never a path, and the state
    /// is a known one.
    fn has_plain_names(&self) -> bool {
        let id = self.session.as_bytes();
        let plain = |b: &u8| b.is_ascii_alphanumeric() || b"._-".contains(b);
        let is_id = (1..=128).contains(&id.len()) && id[0] != b'.' && id.iter().all(plain);
        let states = ["running", "blocked", "idle", "error", "gone"];
        is_id && is_agent_name(&self.agent) && states.contains(&self.state.as_str())
    }

    /// The name of the session among all agents' sessions.
    #[must_use]
    pub fn key(&self) -> String {
        [self.agent.as_str(), &self.session].join("/")
    }

    /// The name of the folder the session is in.
    #[must_use]
    pub fn project(&self) -> &str {
        match self.folder.trim_end_matches('/') {
            "" if self.folder.is_empty() => ".",
            "" => "/",
            folder => folder.rsplit('/').next().unwrap_or(folder),
        }
    }
}

/// The last event of each session that is not gone, from the state files the
/// hooks write.
#[must_use]
pub fn live_events(environment: &Environment) -> Vec<Event> {
    let folder = environment
        .folder("XDG_STATE_HOME", ".local/state")
        .join("dot/cli/agents");
    let now = environment.now_seconds();
    let files = entries(&folder)
        .into_iter()
        .flat_map(|agent| entries(&agent));
    files
        .filter(|path| path.as_os_str().as_encoded_bytes().ends_with(b".json"))
        .filter_map(|path| read_state(&path))
        .filter(|event| event.state != "gone" && now - event.second < LIVE)
        .collect()
}

fn entries(folder: &Path) -> Vec<PathBuf> {
    let entries = fs::read_dir(folder).into_iter().flatten().flatten();
    entries.map(|entry| entry.path()).collect()
}

fn read_state(path: &Path) -> Option<Event> {
    let limit = u64::try_from(super::MAX_RECORD).ok()?;
    fs::metadata(path)
        .ok()
        .filter(|about| about.is_file() && about.len() <= limit)?;
    Event::parse(&fs::read(path).ok()?)
}

/// How many sessions are live, and how many of them wait for the user.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct AgentCount {
    /// The sessions that are not gone.
    pub live: usize,
    /// Those that are blocked.
    pub blocked: usize,
}

impl AgentCount {
    /// Counts the sessions of the state files.
    #[must_use]
    pub fn of(environment: &Environment) -> Self {
        let events = live_events(environment);
        let blocked = events
            .iter()
            .filter(|event| event.state == "blocked")
            .count();
        Self {
            live: events.len(),
            blocked,
        }
    }

    /// `3 agents · 1 blocked`; "" when there are none.
    #[must_use]
    pub fn label(self) -> String {
        let agents = match self.live {
            0 => return String::new(),
            1 => "1 agent".to_owned(),
            live => format!("{live} agents"),
        };
        match self.blocked {
            0 => agents,
            blocked => format!("{agents} · {blocked} blocked"),
        }
    }
}
