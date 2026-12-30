// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Beonux's own AI, a small model on this computer. It has no memory of its
//! own and little room: each request holds as much of the talk as fits. It
//! can use no tool, so it never asks.

use super::{Answer, Event, Outcome, Reply, Wire};
use crate::beonux::{END, NAME, STOP};
use crate::json::Value;

/// How many tokens fit, as Beonux starts it.
const ROOM: u64 = 4096;
/// The most tokens of one answer.
const ANSWER: u32 = 1024;
/// The most bytes of the talk that are sent: with the answer they fit.
const TALK: usize = 9_000;
/// What it is told of itself.
const RULES: &str = "You are Beonux AI, a helpful assistant in the terminal of a Linux computer. \
    You help with questions, commands and writing. Be brief unless asked for more. \
    You see only this conversation. When a command helps, write it down: the person runs it.";

/// A talk with it.
#[derive(Default)]
pub struct Beonux {
    /// Who said what: the person or the model, the oldest first.
    said: Vec<(&'static str, String)>,
    /// The answer so far.
    answer: String,
    working: bool,
    stopping: bool,
    failed: Option<String>,
}

impl Beonux {
    /// The request: the rules, and the latest of the talk that fits.
    fn request(&self) -> Value {
        let mut room = TALK;
        let mut from = self.said.len().saturating_sub(1);
        while from > 0 {
            room = room.saturating_sub(self.said[from].1.len());
            if self.said[from - 1].1.len() > room {
                break;
            }
            from -= 1;
        }
        let message = |(role, text): (&str, &str)| {
            Value::object([("role", role.into()), ("content", text.into())])
        };
        let rules = std::iter::once(("system", RULES));
        let said = self.said[from..].iter().map(|(who, t)| (*who, t.as_str()));
        let usage = Value::object([("include_usage", Value::Bool(true))]);
        Value::object([
            ("stream", Value::Bool(true)),
            ("stream_options", usage),
            ("max_tokens", Value::Number(ANSWER.to_string())),
            (
                "messages",
                Value::Array(rules.chain(said).map(message).collect()),
            ),
        ])
    }

    /// The answer is over, in one way or another.
    fn end(&mut self) -> Event {
        self.working = false;
        let answer = std::mem::take(&mut self.answer);
        if answer.is_empty() {
            // Unanswered, it would be asked again with the next one.
            self.said.pop();
        } else {
            self.said.push(("assistant", answer));
        }
        let stopped = std::mem::take(&mut self.stopping);
        Event::Done(match self.failed.take() {
            _ if stopped => Outcome::Stopped,
            Some(why) => Outcome::Failed(why),
            None if self.said.last().is_none_or(|(who, _)| *who == "user") => {
                Outcome::Failed("Beonux AI ended before it answered.".to_owned())
            }
            None => Outcome::Finished,
        })
    }
}

/// What the person can do about `error`.
fn reason(error: &Value) -> String {
    match error.get("type").as_str() {
        "exceed_context_size_error" => {
            "This is too long for Beonux AI. Send less at once, or choose another AI with /ai."
                .to_owned()
        }
        "unavailable_error" => {
            "Beonux AI is still loading its model. Try again in a few seconds.".to_owned()
        }
        _ => error.get("message").as_str().to_owned(),
    }
}

impl Wire for Beonux {
    fn command(&self) -> Vec<String> {
        vec![NAME.to_owned()]
    }

    fn greet(&mut self) -> Reply {
        Reply::default()
    }

    fn read(&mut self, line: &str) -> Reply {
        let mut out = Reply::default();
        if !self.working {
            return out;
        }
        if line == END {
            // It runs here, so it costs nothing.
            out.event(Event::Spent(Some(0)));
            out.event(self.end());
            return out;
        }
        let piece = Value::parse(line).unwrap_or_default();
        if !piece.get("error").is_null() {
            self.failed = Some(reason(piece.get("error")));
        }
        let text = piece.at("choices.0.delta.content").as_str();
        if !text.is_empty() && !self.stopping {
            self.answer.push_str(text);
            out.event(Event::Text(text.to_owned()));
        }
        if let Some(used) = piece.at("usage.total_tokens").as_u64() {
            out.event(Event::Context(used, ROOM));
        }
        out
    }

    fn prompt(&mut self, text: &str) -> Reply {
        self.said.push(("user", text.to_owned()));
        self.working = true;
        let mut out = Reply::default();
        out.line(&self.request());
        out
    }

    fn answer(&mut self, _id: &str, _answer: Answer) -> Reply {
        Reply::default()
    }

    fn stop(&mut self) -> Reply {
        self.stopping = true;
        Reply {
            events: Vec::new(),
            lines: vec![STOP.to_owned()],
        }
    }
}

#[cfg(test)]
mod tests;
