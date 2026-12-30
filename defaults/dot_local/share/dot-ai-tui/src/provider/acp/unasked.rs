// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Whether an agent changed a file that nobody was asked about.
//!
//! dot makes the agents ask that it knows. A new version of one, or a setting
//! of its own, may undo that; then the person must hear of it.

use crate::provider::{Kind, Progress, Tool};

/// What was asked about, and what changes files.
#[derive(Debug, Default)]
pub(super) struct Unasked {
    asked: Vec<String>,
    edits: Vec<String>,
    /// The person said yes for good, or has been told.
    quiet: bool,
}

impl Unasked {
    /// The call `id` is asked about.
    pub(super) fn asked(&mut self, id: &str) {
        self.asked.push(id.to_owned());
    }

    /// The person allowed such calls for the session.
    pub(super) fn for_good(&mut self) {
        self.quiet = true;
    }

    /// Takes in what a call does now. Whether it is the first that changed a
    /// file without a question. Only its first line may say what kind it is.
    pub(super) fn saw(&mut self, tool: &Tool) -> bool {
        if tool.kind == Kind::Edit && !self.edits.contains(&tool.id) {
            self.edits.push(tool.id.clone());
        }
        let changed = tool.progress == Progress::Done && self.edits.contains(&tool.id);
        let is_news = changed && !self.quiet && !self.asked.contains(&tool.id);
        self.quiet |= is_news;
        is_news
    }
}

/// What the person reads then.
pub(super) fn note(agent: &str) -> String {
    format!(
        "{agent} changed a file without asking. Its own settings may allow that; /rewind undoes it."
    )
}
