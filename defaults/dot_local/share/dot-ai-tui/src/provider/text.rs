// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! An agent without a protocol: one run for each message, and what it prints
//! is the answer. It cannot ask, so it is told nothing about asking.

use super::{Answer, Event, Reply, Wire};

/// An agent that is run once for each message.
pub struct Text {
    agent: String,
}

impl Text {
    /// The runs of `agent`.
    #[must_use]
    pub fn new(agent: &str) -> Self {
        Self {
            agent: agent.to_owned(),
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
