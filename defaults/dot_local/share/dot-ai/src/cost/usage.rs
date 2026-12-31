// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The usage in one line of a Claude Code transcript, a Codex rollout or the
//! gateway's log. Prompts, replies and tool output are stepped over.

use crate::prices::Tokens;
use crate::reader::Reader;
use std::borrow::Cow;
use std::collections::BTreeMap;

/// The one of `names` that `name` is, in any case, as Go matches them; else
/// "".
pub(crate) fn known<'n>(name: &str, names: &[&'n str]) -> &'n str {
    names
        .iter()
        .find(|n| n.eq_ignore_ascii_case(name))
        .copied()
        .unwrap_or("")
}

/// Steps over a value nobody asked for.
pub(crate) fn pass(r: &mut Reader<'_>) -> Option<()> {
    r.skip().map(|_| ())
}

/// A request to Claude: a message of the assistant that has a usage.
#[derive(Debug, Default)]
pub(crate) struct ClaudeLine<'a> {
    kind: Cow<'a, str>,
    pub session: Cow<'a, str>,
    pub time: Cow<'a, str>,
    pub id: Cow<'a, str>,
    pub model: Cow<'a, str>,
    pub tokens: Tokens,
    pub surcharge: f64,
}

impl<'a> ClaudeLine<'a> {
    /// `None` when the line is no request to a real model.
    pub(crate) fn parse(line: &'a [u8]) -> Option<Self> {
        let mut out = Self::default();
        let mut usage = None;
        let whole = Reader::document(line, |r, name| {
            match known(name, &["type", "sessionId", "timestamp", "message"]) {
                "type" => out.kind = r.string()?,
                "sessionId" => out.session = r.string()?,
                "timestamp" => out.time = r.string()?,
                "message" => out.read_message(r, &mut usage)?,
                _ => pass(r)?,
            }
            Some(())
        });
        let usage: ClaudeUsage = usage.filter(|_| whole && out.kind == "assistant")?;
        out.tokens = usage.split();
        out.surcharge = usage.surcharge();
        (!out.model.is_empty() && out.model != "<synthetic>").then_some(out)
    }

    fn read_message(
        &mut self,
        r: &mut Reader<'a>,
        usage: &mut Option<ClaudeUsage<'a>>,
    ) -> Option<()> {
        let there = r.members(|r, name| {
            match known(name, &["id", "model", "usage"]) {
                "id" => self.id = r.string()?,
                "model" => self.model = r.string()?,
                "usage" => ClaudeUsage::read(r, usage)?,
                _ => pass(r)?,
            }
            Some(())
        })?;
        if !there {
            *usage = None;
        }
        Some(())
    }
}

#[derive(Debug, Default)]
struct ClaudeUsage<'a> {
    /// All the cache writes are in `cache_write_5m`.
    tokens: Tokens,
    /// The cache writes for five minutes and for an hour.
    lifetimes: Option<(i64, i64)>,
    speed: Cow<'a, str>,
    place: Cow<'a, str>,
}

const CLAUDE_USAGE: [&str; 7] = [
    "input_tokens",
    "cache_creation_input_tokens",
    "cache_read_input_tokens",
    "output_tokens",
    "cache_creation",
    "speed",
    "inference_geo",
];

impl<'a> ClaudeUsage<'a> {
    fn read(r: &mut Reader<'a>, to: &mut Option<Self>) -> Option<()> {
        let mut usage = to.take().unwrap_or_default();
        let there = r.members(|r, name| match known(name, &CLAUDE_USAGE) {
            "input_tokens" => r.integer_into(&mut usage.tokens.input),
            "cache_creation_input_tokens" => r.integer_into(&mut usage.tokens.cache_write_5m),
            "cache_read_input_tokens" => r.integer_into(&mut usage.tokens.cache_read),
            "output_tokens" => r.integer_into(&mut usage.tokens.output),
            "cache_creation" => read_lifetimes(r, &mut usage.lifetimes),
            "speed" => r.string().map(|s| usage.speed = s),
            "inference_geo" => r.string().map(|s| usage.place = s),
            _ => pass(r),
        })?;
        *to = there.then_some(usage);
        Some(())
    }

    /// The tokens, with the cache writes split when the parts add up.
    fn split(&self) -> Tokens {
        let mut tokens = self.tokens;
        if let Some((short, long)) = self.lifetimes {
            if short.wrapping_add(long) == tokens.cache_write_5m {
                (tokens.cache_write_5m, tokens.cache_write_1h) = (short, long);
            }
        }
        tokens
    }

    /// Fast mode doubles a price; US-only inference adds 10%.
    fn surcharge(&self) -> f64 {
        let speed = if self.speed == "fast" { 2.0 } else { 1.0 };
        if self.place == "us" {
            speed * 1.1
        } else {
            speed
        }
    }
}

fn read_lifetimes(r: &mut Reader<'_>, to: &mut Option<(i64, i64)>) -> Option<()> {
    let (mut short, mut long) = to.unwrap_or_default();
    let there = r.members(|r, name| {
        match known(
            name,
            &["ephemeral_5m_input_tokens", "ephemeral_1h_input_tokens"],
        ) {
            "ephemeral_5m_input_tokens" => r.integer_into(&mut short),
            "ephemeral_1h_input_tokens" => r.integer_into(&mut long),
            _ => pass(r),
        }
    })?;
    *to = there.then_some((short, long));
    Some(())
}

/// Claude Code's own cost of its current run, per model.
#[derive(Debug, Default)]
pub(crate) struct RunLine {
    /// When the run began, in seconds.
    pub start: i64,
    pub models: BTreeMap<String, f64>,
}

impl RunLine {
    pub(crate) fn parse(line: &[u8]) -> Option<Self> {
        let mut out = Self::default();
        let mut kind = Cow::default();
        let whole = Reader::document(line, |r, name| {
            match known(name, &["type", "startTime", "modelUsage"]) {
                "type" => r.string().map(|s| kind = s),
                "startTime" => r.integer_into(&mut out.start),
                "modelUsage" => out.read_models(r),
                _ => pass(r),
            }
        });
        let begun = whole && kind == "cost-state" && out.start > 0;
        out.start /= 1000;
        begun.then_some(out)
    }

    fn read_models(&mut self, r: &mut Reader<'_>) -> Option<()> {
        let there = r.members(|r, model| {
            let mut usd = 0.0;
            r.members(|r, name| {
                if known(name, &["costUSD"]).is_empty() {
                    return pass(r);
                }
                r.float_into(&mut usd).map(|_| ())
            })?;
            self.models.insert(model.to_owned(), usd);
            Some(())
        })?;
        if !there {
            self.models.clear();
        }
        Some(())
    }
}

/// What a rollout says that a cost depends on.
#[derive(Debug, PartialEq)]
pub(crate) enum CodexLine<'a> {
    /// The session's id.
    Session(Cow<'a, str>),
    /// The model of the turn.
    Turn(Cow<'a, str>),
    /// The time, and the tokens of the session so far.
    Totals(Cow<'a, str>, Tokens),
}

/// The members of a payload.
#[derive(Debug, Default)]
struct Payload<'a> {
    kind: Cow<'a, str>,
    id: Cow<'a, str>,
    model: Cow<'a, str>,
    totals: Option<Tokens>,
}

impl<'a> CodexLine<'a> {
    pub(crate) fn parse(line: &'a [u8]) -> Option<Self> {
        let (mut time, mut kind, mut payload) =
            (Cow::default(), Cow::default(), Payload::default());
        let whole = Reader::document(line, |r, name| {
            match known(name, &["timestamp", "type", "payload"]) {
                "timestamp" => time = r.string()?,
                "type" => kind = r.string()?,
                "payload" => payload.read(r)?,
                _ => pass(r)?,
            }
            Some(())
        });
        whole.then(|| Self::of(&kind, time, payload))?
    }

    fn of(kind: &str, time: Cow<'a, str>, payload: Payload<'a>) -> Option<Self> {
        match kind {
            "session_meta" => Some(Self::Session(payload.id)),
            "turn_context" => Some(Self::Turn(payload.model)),
            "event_msg" if payload.kind == "token_count" => {
                payload.totals.map(|totals| Self::Totals(time, totals))
            }
            _ => None,
        }
    }
}

impl<'a> Payload<'a> {
    fn read(&mut self, r: &mut Reader<'a>) -> Option<()> {
        r.members(|r, name| {
            match known(name, &["type", "id", "model", "info"]) {
                "type" => self.kind = r.string()?,
                "id" => self.id = r.string()?,
                "model" => self.model = r.string()?,
                "info" => read_info(r, &mut self.totals)?,
                _ => pass(r)?,
            }
            Some(())
        })
        .map(|_| ())
    }
}

/// The totals of a `token_count`; the cached input is counted apart.
fn read_info(r: &mut Reader<'_>, to: &mut Option<Tokens>) -> Option<()> {
    let (mut all, mut cached, mut written, mut output) = (0, 0, 0, 0);
    let there = r.members(|r, name| {
        if known(name, &["total_token_usage"]).is_empty() {
            return pass(r);
        }
        let mut read = |r: &mut Reader<'_>, name: &str| match known(name, &CODEX_USAGE) {
            "input_tokens" => r.integer_into(&mut all),
            "cached_input_tokens" => r.integer_into(&mut cached),
            "cache_write_input_tokens" => r.integer_into(&mut written),
            "output_tokens" => r.integer_into(&mut output),
            _ => pass(r),
        };
        r.members(&mut read).map(|_| ())
    })?;
    let input = all.wrapping_sub(cached).wrapping_sub(written);
    let totals = Tokens {
        input,
        cache_write_5m: written,
        cache_read: cached,
        output,
        ..Tokens::default()
    };
    *to = there.then_some(totals);
    Some(())
}

const CODEX_USAGE: [&str; 4] = [
    "input_tokens",
    "cached_input_tokens",
    "cache_write_input_tokens",
    "output_tokens",
];

/// One line of the gateway's log.
#[derive(Debug, Default)]
pub(crate) struct GatewayLine<'a> {
    pub time: Cow<'a, str>,
    pub model: Cow<'a, str>,
    pub tokens: Tokens,
    /// What Claude Code said the request cost, when it did.
    pub usd: Option<f64>,
}

impl<'a> GatewayLine<'a> {
    pub(crate) fn parse(line: &'a [u8]) -> Option<Self> {
        let mut out = Self::default();
        let whole = Reader::document(line, |r, name| {
            match known(name, &["time", "model", "tokens", "cost_usd"]) {
                "time" => out.time = r.string()?,
                "model" => out.model = r.string()?,
                "tokens" => read_tokens(r, &mut out.tokens)?,
                "cost_usd" => {
                    let mut usd = 0.0;
                    out.usd = r.float_into(&mut usd)?.then_some(usd);
                }
                _ => pass(r)?,
            }
            Some(())
        });
        (whole && !out.model.is_empty()).then_some(out)
    }
}

/// Tokens as the gateway and the cost index write them.
pub(crate) fn read_tokens(r: &mut Reader<'_>, to: &mut Tokens) -> Option<()> {
    const NAMES: [&str; 5] = [
        "input",
        "cache_write_5m",
        "cache_write_1h",
        "cache_read",
        "output",
    ];
    r.members(|r, name| match known(name, &NAMES) {
        "input" => r.integer_into(&mut to.input),
        "cache_write_5m" => r.integer_into(&mut to.cache_write_5m),
        "cache_write_1h" => r.integer_into(&mut to.cache_write_1h),
        "cache_read" => r.integer_into(&mut to.cache_read),
        "output" => r.integer_into(&mut to.output),
        _ => pass(r),
    })
    .map(|_| ())
}
