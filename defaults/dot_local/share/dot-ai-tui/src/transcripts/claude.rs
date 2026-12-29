// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! One line of a Claude Code transcript.

use super::live::{State, Usage};
use crate::cost::{known, pass};
use crate::reader::Reader;
use std::borrow::Cow;

/// What is read of a line. The content stays JSON until it is asked for.
#[derive(Debug, Default)]
pub(super) struct Line<'a> {
    pub kind: Cow<'a, str>,
    pub subtype: Cow<'a, str>,
    pub folder: Cow<'a, str>,
    pub branch: Cow<'a, str>,
    pub title: Cow<'a, str>,
    /// Claude Code wrote it itself, not the user.
    pub is_meta: bool,
    pub message: Option<Message<'a>>,
}

#[derive(Debug, Default)]
pub(super) struct Message<'a> {
    pub id: Cow<'a, str>,
    pub model: Cow<'a, str>,
    pub stop: Cow<'a, str>,
    pub usage: Option<Usage>,
    content: &'a [u8],
}

const LINE: [&str; 7] = [
    "type",
    "subtype",
    "cwd",
    "gitBranch",
    "aiTitle",
    "isMeta",
    "message",
];

impl<'a> Line<'a> {
    /// `None` for what is no line, and for a subagent's.
    pub(super) fn parse(text: &'a [u8]) -> Option<Self> {
        let mut out = Self::default();
        let mut is_sidechain = false;
        let whole = Reader::document(text, |r, name| match known(name, &["isSidechain"]) {
            "" => out.read_member(r, name),
            _ => r.bool_into(&mut is_sidechain),
        });
        (whole && !is_sidechain).then_some(out)
    }

    fn read_member(&mut self, r: &mut Reader<'a>, name: &str) -> Option<()> {
        match known(name, &LINE) {
            "type" => self.kind = r.string()?,
            "subtype" => self.subtype = r.string()?,
            "cwd" => self.folder = r.string()?,
            "gitBranch" => self.branch = r.string()?,
            "aiTitle" => self.title = r.string()?,
            "isMeta" => r.bool_into(&mut self.is_meta)?,
            "message" => Message::read(r, &mut self.message)?,
            _ => pass(r)?,
        }
        Some(())
    }

    /// What the user typed, if this line is a prompt.
    pub(super) fn prompt(&self) -> Option<String> {
        let message = self
            .message
            .as_ref()
            .filter(|_| self.kind == "user" && !self.is_meta)?;
        let text = message.text();
        // What a command or a hook put in begins with a tag.
        let is_typed = !text.trim_start().starts_with('<') && !text.trim().is_empty();
        is_typed.then_some(text)
    }
}

const MESSAGE: [&str; 5] = ["id", "model", "stop_reason", "usage", "content"];
const USAGE: [&str; 4] = [
    "input_tokens",
    "cache_creation_input_tokens",
    "cache_read_input_tokens",
    "output_tokens",
];

impl<'a> Message<'a> {
    /// Reads the message; it stays `None` when it is `null`.
    fn read(r: &mut Reader<'a>, to: &mut Option<Self>) -> Option<()> {
        let mut out = Self::default();
        let there = r.members(|r, name| {
            match known(name, &MESSAGE) {
                "id" => out.id = r.string()?,
                "model" => out.model = r.string()?,
                "stop_reason" => out.stop = r.string()?,
                "usage" => out.read_usage(r)?,
                "content" => out.content = r.skip()?,
                _ => pass(r)?,
            }
            Some(())
        })?;
        *to = there.then_some(out);
        Some(())
    }

    fn read_usage(&mut self, r: &mut Reader<'a>) -> Option<()> {
        let mut usage = Usage::default();
        let there = r.members(|r, name| match known(name, &USAGE) {
            "input_tokens" => r.integer_into(&mut usage.input),
            "cache_creation_input_tokens" => r.integer_into(&mut usage.cache_write),
            "cache_read_input_tokens" => r.integer_into(&mut usage.cache_read),
            "output_tokens" => r.integer_into(&mut usage.output),
            _ => pass(r),
        })?;
        self.usage = there.then_some(usage);
        Some(())
    }

    /// The blocks of the content; none when it is one text.
    fn blocks(&self) -> Vec<Block<'a>> {
        let mut out = Vec::new();
        let _ = Reader::new(self.content).items(|r| {
            let mut block = Block::default();
            r.members(|r, name| {
                match known(name, &["type", "name", "text"]) {
                    "type" => block.kind = r.string()?,
                    "name" => block.name = r.string()?,
                    "text" => block.text = r.string()?,
                    _ => pass(r)?,
                }
                Some(())
            })?;
            out.push(block);
            Some(())
        });
        out
    }

    /// The first text of the content.
    fn text(&self) -> String {
        if let Some(text) = Reader::new(self.content).string() {
            return text.into_owned();
        }
        let text = self.blocks().into_iter().find(|block| block.kind == "text");
        text.map(|block| block.text.into_owned())
            .unwrap_or_default()
    }

    /// The state after a message of the user: a prompt or a tool's result
    /// starts the model, an interruption ends the turn.
    pub(super) fn state_after_user(&self) -> State {
        let stops = |block: &Block<'_>| {
            block.kind == "text" && block.text.starts_with("[Request interrupted")
        };
        if self.blocks().iter().any(stops) {
            State::Idle
        } else {
            State::Working
        }
    }

    /// The state after a message of the assistant: a tool that is called, the
    /// end of the turn, or more to come.
    pub(super) fn state_after_assistant(&self) -> State {
        if let Some(tool) = self
            .blocks()
            .into_iter()
            .find(|block| block.kind == "tool_use")
        {
            return State::Tool(tool.name.into_owned());
        }
        match self.stop.as_ref() {
            "end_turn" | "stop_sequence" | "max_tokens" | "refusal" => State::Idle,
            _ => State::Working,
        }
    }
}

#[cfg(any(test, fuzzing))]
impl Message<'_> {
    /// Each state the message may lead to.
    pub(super) fn states(&self) -> [State; 2] {
        [self.state_after_user(), self.state_after_assistant()]
    }
}

#[derive(Debug, Default)]
struct Block<'a> {
    kind: Cow<'a, str>,
    name: Cow<'a, str>,
    text: Cow<'a, str>,
}
