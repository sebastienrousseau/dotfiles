// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! One line of a Codex rollout.

use super::live::{State, Usage};
use crate::cost::{known, pass};
use crate::reader::Reader;
use std::borrow::Cow;

#[derive(Debug, Default)]
pub(super) struct Line<'a> {
    pub kind: Cow<'a, str>,
    pub payload: Payload<'a>,
}

#[derive(Debug, Default)]
pub(super) struct Payload<'a> {
    pub kind: Cow<'a, str>,
    pub id: Cow<'a, str>,
    pub folder: Cow<'a, str>,
    pub model: Cow<'a, str>,
    pub branch: Cow<'a, str>,
    name: Cow<'a, str>,
    message: Cow<'a, str>,
    pub count: Option<Count>,
}

/// What a `token_count` says.
#[derive(Debug, Default, Clone, Copy)]
pub(super) struct Count {
    pub total: Usage,
    /// The size of the last prompt.
    pub context: i64,
    /// What the model can take.
    pub window: i64,
}

const PAYLOAD: [&str; 8] = [
    "type", "id", "cwd", "model", "name", "message", "git", "info",
];

impl<'a> Line<'a> {
    pub(super) fn parse(text: &'a [u8]) -> Option<Self> {
        let mut out = Self::default();
        let whole = Reader::document(text, |r, name| {
            match known(name, &["type", "payload"]) {
                "type" => out.kind = r.string()?,
                "payload" => out.payload.read(r)?,
                _ => pass(r)?,
            }
            Some(())
        });
        whole.then_some(out)
    }

    /// What the user typed, if this line is a prompt.
    pub(super) fn prompt(&self) -> Option<&str> {
        let is_prompt = self.kind == "event_msg" && self.payload.kind == "user_message";
        Some(self.payload.message.as_ref()).filter(|text| is_prompt && !text.trim().is_empty())
    }

    /// The state after this line, if it changes it.
    pub(super) fn state(&self) -> Option<State> {
        let p = &self.payload;
        Some(match (self.kind.as_ref(), p.kind.as_ref()) {
            ("response_item", "function_call" | "custom_tool_call" | "local_shell_call") => {
                State::Tool(p.name.clone().into_owned())
            }
            ("response_item", "function_call_output" | "custom_tool_call_output")
            | ("event_msg", "task_started") => State::Working,
            ("event_msg", "task_complete" | "turn_aborted") => State::Idle,
            _ => return None,
        })
    }
}

impl<'a> Payload<'a> {
    fn read(&mut self, r: &mut Reader<'a>) -> Option<()> {
        r.members(|r, name| {
            match known(name, &PAYLOAD) {
                "type" => self.kind = r.string()?,
                "id" => self.id = r.string()?,
                "cwd" => self.folder = r.string()?,
                "model" => self.model = r.string()?,
                "name" => self.name = r.string()?,
                // Other events have an object here.
                "message" => self.message = Reader::new(r.skip()?).string().unwrap_or_default(),
                "git" => self.read_branch(r)?,
                "info" => Count::read(r, &mut self.count)?,
                _ => pass(r)?,
            }
            Some(())
        })
        .map(|_| ())
    }

    fn read_branch(&mut self, r: &mut Reader<'a>) -> Option<()> {
        r.members(|r, name| {
            if known(name, &["branch"]).is_empty() {
                return pass(r);
            }
            self.branch = r.string()?;
            Some(())
        })
        .map(|_| ())
    }
}

const INFO: [&str; 3] = [
    "total_token_usage",
    "last_token_usage",
    "model_context_window",
];

impl Count {
    /// Reads the count; it stays `None` when it is `null`.
    fn read(r: &mut Reader<'_>, to: &mut Option<Self>) -> Option<()> {
        let mut out = Self::default();
        let (mut last, mut unused) = (Usage::default(), 0);
        let there = r.members(|r, name| match known(name, &INFO) {
            "total_token_usage" => read_usage(r, &mut out.total, &mut unused),
            "last_token_usage" => read_usage(r, &mut last, &mut out.context),
            "model_context_window" => r.integer_into(&mut out.window),
            _ => pass(r),
        })?;
        *to = there.then_some(out);
        Some(())
    }
}

const USAGE: [&str; 4] = [
    "input_tokens",
    "cached_input_tokens",
    "output_tokens",
    "total_tokens",
];

/// Codex counts the cached input within the input; here it stands apart.
fn read_usage(r: &mut Reader<'_>, to: &mut Usage, total: &mut i64) -> Option<()> {
    let mut input = 0;
    r.members(|r, name| match known(name, &USAGE) {
        "input_tokens" => r.integer_into(&mut input),
        "cached_input_tokens" => r.integer_into(&mut to.cache_read),
        "output_tokens" => r.integer_into(&mut to.output),
        "total_tokens" => r.integer_into(total),
        _ => pass(r),
    })?;
    to.input = input.wrapping_sub(to.cache_read);
    Some(())
}
