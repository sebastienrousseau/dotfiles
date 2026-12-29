// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a past session was about, from the two ends of its transcript.

use super::{Agent, Transcript, claude, codex};
use crate::lines::{Lines, each_line};
use crate::sanitise::one_line;
use std::fs::File;
use std::path::PathBuf;
use std::time::SystemTime;

/// How much is read at once.
const STEP: u64 = 64 * 1024;
const ROOM: usize = 64 * 1024;

/// How far the first prompt is looked for: what stands before it are the
/// agent's own instructions.
const MAX_HEAD: u64 = 1 << 20;

/// The longest title, in characters.
const MAX_TITLE: usize = 200;

/// A past session. The texts are cleaned and safe to print.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Summary {
    /// Whose session it is.
    pub agent: Agent,
    /// The id by which the agent takes it up again.
    pub id: String,
    /// The folder it was in.
    pub folder: String,
    /// The branch it was on.
    pub branch: String,
    /// The title the agent gave it, else the first prompt.
    pub title: String,
    /// The last activity.
    pub written: SystemTime,
    /// The transcript.
    pub path: PathBuf,
}

impl Summary {
    pub(super) fn read(transcript: &Transcript) -> Option<Self> {
        let file = File::open(&transcript.path).ok()?;
        let mut ends = Ends::default();
        ends.read_head(&file, transcript);
        if transcript.agent == Agent::Claude {
            ends.read_title(&file, transcript.size);
        }
        let is_empty = ends.folder.is_empty() && ends.prompt.is_empty() && ends.title.is_empty();
        if is_empty {
            return None;
        }
        let title = if ends.title.is_empty() {
            &ends.prompt
        } else {
            &ends.title
        };
        Some(Self {
            agent: transcript.agent,
            id: if ends.id.is_empty() {
                transcript.stem()
            } else {
                one_line(&ends.id)
            },
            folder: one_line(&ends.folder),
            branch: one_line(&ends.branch),
            title: one_line(title.trim()).chars().take(MAX_TITLE).collect(),
            written: transcript.written,
            path: transcript.path.clone(),
        })
    }
}

/// What the two ends of a transcript say.
#[derive(Debug, Default)]
struct Ends {
    id: String,
    folder: String,
    branch: String,
    title: String,
    prompt: String,
}

impl Ends {
    /// Reads on until the folder and the first prompt are found.
    fn read_head(&mut self, file: &File, transcript: &Transcript) {
        let end = transcript.size.min(MAX_HEAD);
        let mut lines = Lines::of(ROOM);
        let (mut from, mut to) = (0, 0);
        while to < end && (self.folder.is_empty() || self.prompt.is_empty()) {
            to = (to + STEP).min(end);
            from = lines.read(file, from, to, |text| {
                each_line(text, &[], |line| match transcript.agent {
                    Agent::Claude => self.read_claude(line),
                    Agent::Codex => self.read_codex(line),
                });
            });
        }
    }

    fn read_claude(&mut self, line: &[u8]) {
        if !self.folder.is_empty() && !self.prompt.is_empty() {
            return;
        }
        let Some(line) = claude::Line::parse(line) else {
            return;
        };
        set_first(&mut self.folder, &line.folder);
        set_first(&mut self.branch, &line.branch);
        if self.prompt.is_empty() {
            self.prompt = line.prompt().unwrap_or_default();
        }
    }

    fn read_codex(&mut self, line: &[u8]) {
        if !self.folder.is_empty() && !self.prompt.is_empty() {
            return;
        }
        let Some(line) = codex::Line::parse(line) else {
            return;
        };
        if line.kind == "session_meta" {
            set_first(&mut self.id, &line.payload.id);
            set_first(&mut self.folder, &line.payload.folder);
            set_first(&mut self.branch, &line.payload.branch);
        }
        set_first(&mut self.prompt, line.prompt().unwrap_or_default());
    }

    /// Claude Code writes the title again as the session goes on: the last
    /// one counts, and it stands near the end.
    fn read_title(&mut self, file: &File, size: u64) {
        let from = size.saturating_sub(STEP);
        Lines::of(ROOM).read(file, from, size, |text| {
            each_line(text, &[b"\"aiTitle\""], |line| {
                let title = claude::Line::parse(line).map(|line| line.title.into_owned());
                self.title = title
                    .filter(|t| !t.is_empty())
                    .unwrap_or(std::mem::take(&mut self.title));
            });
        });
    }
}

fn set_first(to: &mut String, text: &str) {
    if to.is_empty() {
        text.clone_into(to);
    }
}
