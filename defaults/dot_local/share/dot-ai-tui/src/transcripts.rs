// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The sessions Claude Code and Codex keep on disk
//! (`~/.claude/projects/<folder>/<id>.jsonl` and
//! `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`).
//!
//! [`list`] finds all of them and opens none, so it is quick with thousands;
//! [`Transcript::summary`] then reads the beginning and the end of one, for
//! those that are shown. [`Scanner`] follows the ones in use.
//!
//! ```no_run
//! use dot_ai::environment::Environment;
//! use dot_ai::transcripts::{Roots, list};
//!
//! let roots = Roots::of(&Environment::current());
//! for transcript in list(&roots).iter().take(20) {
//!     if let Some(session) = transcript.summary() {
//!         println!("{} {} {}", session.agent.name(), session.id, session.title);
//!     }
//! }
//! ```

mod claude;
mod codex;
mod live;
mod summary;

pub use live::{Live, Scanner, State};
pub use summary::Summary;

use crate::cost::{each_transcript, folders_by_day};
use crate::environment::Environment;
use std::cmp::Reverse;
use std::fs::{self, DirEntry};
use std::path::{Path, PathBuf};
use std::time::SystemTime;

/// An agent whose transcripts are read.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Agent {
    /// Claude Code.
    Claude,
    /// Codex.
    Codex,
}

impl Agent {
    /// The agent's name in the roster.
    #[must_use]
    pub fn name(self) -> &'static str {
        match self {
            Self::Claude => "claude",
            Self::Codex => "codex",
        }
    }
}

/// Where the agents keep their transcripts.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Roots {
    /// Claude Code's `projects`.
    pub claude: PathBuf,
    /// Codex's `sessions`.
    pub codex: PathBuf,
}

impl Roots {
    /// Where this user's are.
    #[must_use]
    pub fn of(environment: &Environment) -> Self {
        Self {
            claude: environment
                .folder("CLAUDE_CONFIG_DIR", ".claude")
                .join("projects"),
            codex: environment.folder("CODEX_HOME", ".codex").join("sessions"),
        }
    }
}

/// One transcript, not yet opened.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Transcript {
    /// Whose it is.
    pub agent: Agent,
    /// The file.
    pub path: PathBuf,
    /// Its length.
    pub size: u64,
    /// When it was last written: the time of the last activity.
    pub written: SystemTime,
}

impl Transcript {
    fn of(agent: Agent, entry: &DirEntry) -> Option<Self> {
        let about = entry.metadata().ok().filter(fs::Metadata::is_file)?;
        Some(Self {
            agent,
            path: entry.path(),
            size: about.len(),
            written: about.modified().ok()?,
        })
    }

    /// What the session is about; `None` when nobody said anything in it, or
    /// it cannot be read.
    #[must_use]
    pub fn summary(&self) -> Option<Summary> {
        Summary::read(self)
    }

    /// The name of the file, which is the session's id unless it says another.
    fn stem(&self) -> String {
        self.path
            .file_stem()
            .unwrap_or_default()
            .to_string_lossy()
            .into_owned()
    }
}

/// Every session, the one used last first. A subagent's transcript is part of
/// its session and is not listed.
#[must_use]
pub fn list(roots: &Roots) -> Vec<Transcript> {
    let mut out = claude_transcripts(&roots.claude);
    for folder in folders_by_day(&roots.codex, i64::MIN..=i64::MAX) {
        add_transcripts(&mut out, Agent::Codex, &folder, 0);
    }
    out.sort_by_key(|transcript| Reverse(transcript.written));
    out
}

fn claude_transcripts(root: &Path) -> Vec<Transcript> {
    let mut out = Vec::new();
    add_transcripts(&mut out, Agent::Claude, root, 1);
    // A file beside the projects belongs to none.
    out.retain(|transcript| transcript.path.parent() != Some(root));
    out
}

fn add_transcripts(out: &mut Vec<Transcript>, agent: Agent, folder: &Path, depth: usize) {
    each_transcript(folder, depth, &mut |entry| {
        out.extend(Transcript::of(agent, entry));
    });
}

/// Reads a line as each agent's.
#[cfg(any(test, fuzzing))]
pub(crate) fn read_line(line: &[u8]) {
    let _ = claude::Line::parse(line).map(|line| (line.prompt(), line.message.map(|m| m.states())));
    let _ = codex::Line::parse(line).map(|line| (line.prompt().map(str::len), line.state()));
}

#[cfg(test)]
mod tests;
