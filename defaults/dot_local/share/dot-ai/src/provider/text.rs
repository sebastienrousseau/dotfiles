// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! An agent without a protocol: one run for each message, and what it prints
//! is the answer. It cannot ask, so it is told nothing about asking.

use super::{Answer, Event, Reply, Wire};

/// An agent that is run once for each message.
pub struct Text {
    agent: String,
    /// What it says before its answer: which version it is, and the like.
    before: bool,
}

/// How a line of what Aider says of itself begins.
const OF_AIDER: [&str; 9] = [
    "Aider v",
    "Model:",
    "Main model:",
    "Weak model:",
    "Editor model:",
    "Git repo:",
    "Repo-map:",
    "Analytics have",
    "Warning: Input is not a terminal",
];

impl Text {
    /// Whether `line` is not a part of the answer.
    fn is_aside(&mut self, line: &str) -> bool {
        if self.agent != "aider" {
            return false;
        }
        if line.starts_with("Tokens: ") && line.contains(" sent, ") {
            return true;
        }
        let line = line.trim_matches(['─', '-', ' ', '\r']);
        self.before &= line.is_empty() || OF_AIDER.iter().any(|start| line.starts_with(start));
        self.before
    }

    /// The runs of `agent`.
    #[must_use]
    pub fn new(agent: &str) -> Self {
        Self {
            agent: agent.to_owned(),
            before: true,
        }
    }
}

impl Wire for Text {
    fn command(&self) -> Vec<String> {
        vec![self.agent.clone()]
    }

    fn greet(&mut self) -> Reply {
        Reply::default()
    }

    fn read(&mut self, line: &str) -> Reply {
        if self.is_aside(line) {
            return Reply::default();
        }
        Reply {
            events: vec![Event::Text(format!("{line}\n"))],
            lines: Vec::new(),
        }
    }

    /// The process is given the message as its argument, not as a line.
    fn prompt(&mut self, _text: &str) -> Reply {
        Reply::default()
    }

    fn answer(&mut self, _id: &str, _answer: Answer) -> Reply {
        Reply::default()
    }

    fn stop(&mut self) -> Reply {
        Reply::default()
    }
}
