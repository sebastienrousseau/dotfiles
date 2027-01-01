// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Whether a thread's agent may work: what it used, and what it may.

use super::Conversation;
use crate::provider::{Protocol, protocol};

impl Conversation {
    /// Whether it can be told what the agent costs: a limit of money can only
    /// be kept then.
    #[must_use]
    pub fn knows_its_cost(&self) -> bool {
        let says = matches!(
            protocol(&self.head.agent),
            Protocol::Claude | Protocol::Codex | Protocol::Beonux
        );
        self.priced.unwrap_or(says)
    }

    /// Whether it tells its steps: one that only prints an answer does not.
    #[must_use]
    pub fn tells_its_steps(&self) -> bool {
        !matches!(
            protocol(&self.head.agent),
            Protocol::Text | Protocol::Beonux
        )
    }

    /// Why the agent may not work now, with so many seconds more of work than
    /// were counted.
    #[must_use]
    pub fn over_its_limit(&self, seconds: u64) -> Option<String> {
        let mut used = self.head.used;
        used.seconds += seconds;
        let limit = self.head.limit;
        if let Some(reached) = limit.reached(used) {
            return Some(format!("The limit of {reached} is reached."));
        }
        let unknown = if limit.money > 0 && self.priced == Some(false) {
            "What this agent costs is not known, so the limit of money"
        } else if limit.steps > 0 && !self.tells_its_steps() {
            "This agent does not tell its steps, so their limit"
        } else {
            return None;
        };
        Some(format!("{unknown} cannot be kept."))
    }
}
