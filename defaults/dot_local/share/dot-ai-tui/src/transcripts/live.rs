// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The sessions in use: what each agent does now, and its tokens. Files are
//! followed, so that a scan reads only what was added since the one before
//! it. Prompts, replies and tool output are not kept.

use super::{Agent, Roots, Transcript, add_transcripts, claude, claude_transcripts, codex};
use crate::cost::folders_by_day;
use crate::environment::seconds_of;
use crate::lines::{Lines, each_line};
use crate::zone::Zone;
use std::collections::HashMap;
use std::fs::{self, File};
use std::path::PathBuf;
use std::time::{Duration, SystemTime};

/// A transcript untouched for longer is not in use.
const IN_USE: Duration = Duration::from_secs(24 * 3600);

/// Between two listings of all folders, only the known files are looked at.
const RELIST: Duration = Duration::from_secs(10);

/// The most sessions a scan gives.
const MAX_SESSIONS: usize = 40;

/// How much of a long transcript is read at first: the end of it.
const TAIL: u64 = 4 << 20;

/// What a session does.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub enum State {
    /// Nothing was said yet.
    #[default]
    New,
    /// The model writes.
    Working,
    /// This tool was called: it runs, or waits for the user's consent.
    Tool(String),
    /// The turn has ended; the user is next.
    Idle,
}

/// Tokens of one message, or of a session.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub(super) struct Usage {
    pub input: i64,
    pub cache_write: i64,
    pub cache_read: i64,
    pub output: i64,
}

/// One session in use. The texts come from the transcript as they are: clean
/// them before they are printed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Live {
    /// Whose session it is.
    pub agent: Agent,
    /// Its id.
    pub id: String,
    /// The transcript.
    pub path: PathBuf,
    /// The folder it is in.
    pub folder: String,
    /// The branch it is on.
    pub branch: String,
    /// The model that answers.
    pub model: String,
    /// The title the agent gave it.
    pub title: String,
    /// What it does.
    pub state: State,
    /// The last activity.
    pub written: SystemTime,
    /// Input tokens that were not in the cache.
    pub input: i64,
    /// Input tokens from the cache.
    pub cached: i64,
    /// Output tokens.
    pub output: i64,
    /// The size of the last prompt, in tokens.
    pub context: i64,
    /// What the model can take, when the agent says it; else 0.
    pub window: i64,
    /// Only the end of the file was read: the tokens are more than these.
    pub is_partial: bool,
}

/// One file, as read so far.
#[derive(Debug)]
struct Followed {
    offset: u64,
    /// Claude writes a message once for each block, and repeats its usage.
    last: (String, Usage),
    session: Live,
}

/// Follows the sessions in use.
#[derive(Debug)]
pub struct Scanner {
    roots: Roots,
    zone: Zone,
    files: HashMap<PathBuf, Followed>,
    listed: Option<SystemTime>,
    lines: Lines,
    tail: u64,
}

impl Scanner {
    /// A scanner of these folders, which has read nothing yet. Codex files its
    /// rollouts by the local day.
    #[must_use]
    pub fn new(roots: Roots, zone: Zone) -> Self {
        let lines = Lines::new();
        Self {
            roots,
            zone,
            files: HashMap::new(),
            listed: None,
            lines,
            tail: TAIL,
        }
    }

    /// The sessions written in the last day, the latest first.
    pub fn scan(&mut self, now: SystemTime) -> Vec<Live> {
        let is_recent = |written| now.duration_since(written).is_ok_and(|age| age >= RELIST);
        let found = if self.listed.is_none_or(is_recent) {
            self.listed = Some(now);
            self.listing(now)
        } else {
            self.known_files()
        };
        let mut before = std::mem::take(&mut self.files);
        latest(found, now)
            .into_iter()
            .map(|transcript| {
                let known = before.remove(&transcript.path);
                // A file that is shorter was written anew.
                let known = known.filter(|file| file.offset <= transcript.size);
                let mut file = known.unwrap_or_else(|| Followed::new(&transcript));
                file.read_new(&transcript, &mut self.lines, self.tail);
                let session = file.session.clone();
                self.files.insert(transcript.path, file);
                session
            })
            .collect()
    }

    fn known_files(&self) -> Vec<Transcript> {
        let look = |(path, file): (&PathBuf, &Followed)| {
            let about = fs::metadata(path).ok()?;
            let (agent, path) = (file.session.agent, path.clone());
            Some(Transcript {
                agent,
                path,
                size: about.len(),
                written: about.modified().ok()?,
            })
        };
        self.files.iter().filter_map(look).collect()
    }

    /// All of Claude's sessions, and Codex's that began today or yesterday.
    fn listing(&self, now: SystemTime) -> Vec<Transcript> {
        let mut out = claude_transcripts(&self.roots.claude);
        let today = self.zone.day(seconds_of(now));
        for folder in folders_by_day(&self.roots.codex, today - 1..=today) {
            add_transcripts(&mut out, Agent::Codex, &folder, 0);
        }
        out
    }
}

/// Those in use, the latest first; no more are opened than are given.
fn latest(mut found: Vec<Transcript>, now: SystemTime) -> Vec<Transcript> {
    let is_old = |file: &Transcript| {
        now.duration_since(file.written)
            .is_ok_and(|age| age > IN_USE)
    };
    found.retain(|file| !is_old(file));
    found.sort_by(|a, b| b.written.cmp(&a.written).then_with(|| a.path.cmp(&b.path)));
    found.truncate(MAX_SESSIONS);
    found
}

impl Followed {
    fn new(transcript: &Transcript) -> Self {
        let session = Live {
            agent: transcript.agent,
            id: transcript.stem(),
            path: transcript.path.clone(),
            folder: String::new(),
            branch: String::new(),
            model: String::new(),
            title: String::new(),
            state: State::New,
            written: transcript.written,
            input: 0,
            cached: 0,
            output: 0,
            context: 0,
            window: 0,
            is_partial: false,
        };
        Self {
            offset: 0,
            last: (String::new(), Usage::default()),
            session,
        }
    }

    /// Reads what was added; of much at once, only the last `tail` bytes.
    fn read_new(&mut self, transcript: &Transcript, lines: &mut Lines, tail: u64) {
        self.session.written = transcript.written;
        if transcript.size <= self.offset {
            return;
        }
        let Ok(file) = File::open(&transcript.path) else {
            return;
        };
        if transcript.size - self.offset > tail {
            if self.offset == 0 && self.session.agent == Agent::Codex {
                self.read_first_line(&file, lines, tail);
            }
            // This may be within a line: the rest of it is no JSON, and is
            // dropped.
            self.offset = transcript.size - tail;
            // Codex's counts are of the whole session.
            self.session.is_partial = self.session.agent == Agent::Claude;
        }
        self.offset = lines.read(&file, self.offset, transcript.size, |text| {
            each_line(text, &[], |line| self.read_line(line));
        });
    }

    /// The first line of a rollout names the session, its folder and branch.
    fn read_first_line(&mut self, file: &File, lines: &mut Lines, tail: u64) {
        let mut is_first = true;
        lines.read(file, 0, tail.min(1 << 20), |text| {
            each_line(text, &[], |line| {
                if std::mem::take(&mut is_first) {
                    self.read_line(line);
                }
            });
        });
    }

    fn read_line(&mut self, line: &[u8]) {
        match self.session.agent {
            Agent::Claude => _ = claude::Line::parse(line).map(|line| self.apply_claude(&line)),
            Agent::Codex => _ = codex::Line::parse(line).map(|line| self.apply_codex(&line)),
        }
    }

    fn apply_claude(&mut self, line: &claude::Line<'_>) {
        let s = &mut self.session;
        set(&mut s.folder, &line.folder);
        set(&mut s.branch, &line.branch);
        set(&mut s.title, &line.title);
        match (line.kind.as_ref(), &line.message) {
            ("user", Some(message)) => s.state = message.state_after_user(),
            ("assistant", Some(message)) => self.apply_answer(message),
            ("system", _) if line.subtype == "turn_duration" => s.state = State::Idle,
            _ => {}
        }
    }

    fn apply_answer(&mut self, message: &claude::Message<'_>) {
        if message.model != "<synthetic>" {
            set(&mut self.session.model, &message.model);
        }
        if let Some(usage) = message.usage {
            if message.id == self.last.0 {
                let before = self.last.1;
                self.count(&before, i64::wrapping_sub);
            }
            self.count(&usage, i64::wrapping_add);
            let written = usage.input.wrapping_add(usage.cache_write);
            self.session.context = written.wrapping_add(usage.cache_read);
            self.last = (message.id.clone().into_owned(), usage);
        }
        self.session.state = message.state_after_assistant();
    }

    fn count(&mut self, usage: &Usage, with: fn(i64, i64) -> i64) {
        let s = &mut self.session;
        s.input = with(s.input, usage.input.wrapping_add(usage.cache_write));
        s.cached = with(s.cached, usage.cache_read);
        s.output = with(s.output, usage.output);
    }

    fn apply_codex(&mut self, line: &codex::Line<'_>) {
        let (s, p) = (&mut self.session, &line.payload);
        if line.kind == "session_meta" {
            set(&mut s.id, &p.id);
            set(&mut s.branch, &p.branch);
            set(&mut s.folder, &p.folder);
        } else if line.kind == "turn_context" {
            set(&mut s.model, &p.model);
            set(&mut s.folder, &p.folder);
        }
        if let Some(state) = line.state() {
            s.state = state;
        }
        let is_count = line.kind == "event_msg" && p.kind == "token_count";
        if let Some(count) = p.count.filter(|_| is_count) {
            (s.input, s.cached) = (count.total.input, count.total.cache_read);
            s.output = count.total.output;
            (s.context, s.window) = (count.context, count.window);
        }
    }
}

fn set(to: &mut String, text: &str) {
    if !text.is_empty() {
        text.clone_into(to);
    }
}

#[cfg(test)]
#[path = "live_tests.rs"]
mod tests;
