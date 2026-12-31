// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What one transcript cost, as read so far: a row for each day and model.

use super::usage::{ClaudeLine, CodexLine, GatewayLine, RunLine, known, pass};
use crate::calendar::{DAY, date_text, moment};
use crate::prices::{Tokens, Vendor, price_of};
use crate::reader::Reader;
use crate::search::find;
use crate::zone::Zone;
use std::borrow::Cow;
use std::collections::BTreeMap;
use std::sync::Arc;

/// Who wrote a file.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Source {
    /// Claude Code: a transcript of a session or of one of its subagents.
    Claude,
    /// Codex: a rollout.
    Codex,
    /// The gateway: its usage log.
    Gateway,
}

impl Source {
    /// The name in reports and in the index.
    #[must_use]
    pub fn name(self) -> &'static str {
        match self {
            Self::Claude => "claude",
            Self::Codex => "codex",
            Self::Gateway => "gateway",
        }
    }

    pub(crate) fn named(name: &str) -> Option<Self> {
        [Self::Claude, Self::Codex, Self::Gateway]
            .into_iter()
            .find(|s| s.name() == name)
    }

    /// What marks the lines worth reading; without marks, all are.
    pub(crate) fn marks(self) -> &'static [&'static [u8]] {
        match self {
            Self::Claude => &[b"\"usage\"", RUN_MARK],
            Self::Codex => &[b"\"token_count\"", b"\"turn_context\"", b"\"session_meta\""],
            Self::Gateway => &[],
        }
    }
}

const RUN_MARK: &[u8] = b"\"type\":\"cost-state\"";

/// The tokens and cost of one day, on one model.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Row {
    /// The local day, as `2006-01-02`.
    pub day: String,
    /// The model.
    pub model: String,
    /// How many requests.
    pub requests: i64,
    /// Their tokens.
    pub tokens: Tokens,
    /// Their cost.
    pub usd: f64,
    /// The tokens of a model that has no price.
    pub unpriced: i64,
}

impl Row {
    /// Adds what `more` counts.
    pub fn add(&mut self, more: &Self) {
        self.requests = self.requests.wrapping_add(more.requests);
        self.tokens.add(&more.tokens);
        self.usd += more.usd;
        self.unpriced = self.unpriced.wrapping_add(more.unpriced);
    }
}

/// The last request counted, so that a repeat of it replaces it.
#[derive(Debug, Clone, PartialEq, Default)]
pub(crate) struct Last {
    pub id: String,
    pub key: String,
    pub tokens: Tokens,
    pub usd: f64,
    pub unpriced: i64,
}

/// When a Claude request was made, on which model, and its cost.
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Stamp {
    pub second: i64,
    /// Shared by the stamps in a row that name the same one.
    pub model: Arc<str>,
    pub usd: f64,
}

/// The stamps of a file. Those an index holds stay JSON until they are
/// needed, which is seldom: most files are not written again.
#[derive(Debug, Clone, PartialEq, Default)]
pub(crate) struct Stamps {
    /// A JSON array, or nothing.
    stored: Vec<u8>,
    read: Vec<Stamp>,
}

impl Stamps {
    /// The stamps of an index: a JSON array.
    pub(crate) fn stored(array: &[u8]) -> Self {
        Self {
            stored: array.to_vec(),
            read: Vec::new(),
        }
    }

    /// The JSON array they were stored as, if nothing changed since.
    pub(crate) fn as_stored(&self) -> Option<&str> {
        std::str::from_utf8(&self.stored)
            .ok()
            .filter(|text| !text.is_empty())
    }

    /// All stamps, in order.
    pub(crate) fn list(&self) -> Cow<'_, [Stamp]> {
        if self.stored.is_empty() {
            Cow::Borrowed(&self.read)
        } else {
            Cow::Owned(stored_stamps(&self.stored))
        }
    }

    /// Adds a stamp; in the place of the last one, when it repeats it.
    fn push(&mut self, is_repeat: bool, second: i64, model: &str, usd: f64) {
        if !self.stored.is_empty() {
            self.read = stored_stamps(&std::mem::take(&mut self.stored));
        }
        let model = shared_name(&self.read, model);
        if is_repeat {
            self.read.pop();
        }
        self.read.push(Stamp { second, model, usd });
    }
}

/// `model`, shared with the last stamp when that names the same one.
fn shared_name(stamps: &[Stamp], model: &str) -> Arc<str> {
    let before = stamps.last().map(|s| &s.model).filter(|m| ***m == *model);
    before.map_or_else(|| Arc::from(model), Arc::clone)
}

/// The stamps in the array of an index; one that is damaged ends them.
fn stored_stamps(array: &[u8]) -> Vec<Stamp> {
    let mut out: Vec<Stamp> = Vec::new();
    let _ = Reader::new(array).items(|r| {
        let (mut second, mut model, mut usd) = (0, Cow::default(), 0.0);
        r.members(|r, name| match known(name, &["t", "m", "usd"]) {
            "t" => r.integer_into(&mut second),
            "m" => r.string().map(|name| model = name),
            "usd" => r.float_into(&mut usd).map(|_| ()),
            _ => pass(r),
        })?;
        let model = shared_name(&out, &model);
        out.push(Stamp { second, model, usd });
        Some(())
    });
    out
}

/// Claude Code's own figures for its last run of a session.
#[derive(Debug, Clone, PartialEq, Default)]
pub(crate) struct Run {
    /// When the run began.
    pub start: i64,
    pub day: String,
    pub models: BTreeMap<String, f64>,
}

/// One file, as read so far.
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Ledger {
    pub source: Source,
    pub session: String,
    pub size: u64,
    /// Where the next line begins.
    pub offset: u64,
    pub last: Last,
    /// Codex: the model of the turn.
    pub model: String,
    /// Codex: the tokens of the session so far.
    pub totals: Tokens,
    /// By `day|model`.
    pub rows: BTreeMap<String, Row>,
    pub stamps: Stamps,
    pub run: Option<Run>,
    /// Claude: the time of the last request, as written.
    pub last_time: String,
}

/// What a line does not say itself.
pub(crate) struct Context<'a> {
    pub zone: &'a Zone,
    /// When the file was last written.
    pub written: i64,
    /// The file's name, without `.jsonl`.
    pub name: &'a str,
}

impl Context<'_> {
    /// The local day of a time, or of the file's when that is none.
    fn day(&self, second: Option<i64>) -> String {
        let second = second.unwrap_or(self.written);
        date_text((second + self.zone.offset(second)).div_euclid(DAY))
    }
}

impl Ledger {
    pub(crate) fn new(source: Source) -> Self {
        Self {
            source,
            session: String::new(),
            size: 0,
            offset: 0,
            last: Last::default(),
            model: String::new(),
            totals: Tokens::default(),
            rows: BTreeMap::new(),
            stamps: Stamps::default(),
            run: None,
            last_time: String::new(),
        }
    }

    /// Counts one line; one that says nothing of tokens changes nothing.
    pub(crate) fn read_line(&mut self, line: &[u8], context: &Context<'_>) {
        match self.source {
            Source::Claude if find(line, RUN_MARK).is_some() => self.read_run(line, context),
            Source::Claude => self.read_claude(line, context),
            Source::Codex => self.read_codex(line, context),
            Source::Gateway => self.read_gateway(line, context),
        }
    }

    /// Claude Code writes one message once for each block of its content, and
    /// repeats its usage each time: the id says so.
    fn read_claude(&mut self, line: &[u8], context: &Context<'_>) {
        let Some(line) = ClaudeLine::parse(line) else {
            return;
        };
        self.claim_session(&line.session, context);
        let price = price_of(Vendor::Claude, &line.model, &line.tokens, line.surcharge);
        let is_repeat = !line.id.is_empty() && line.id == self.last.id;
        let second = moment(&line.time);
        self.count(
            &line.id,
            &context.day(second),
            &line.model,
            &line.tokens,
            price,
        );
        if let Some(second) = second {
            self.last_time.clear();
            self.last_time.push_str(&line.time);
            let usd = price.unwrap_or(0.0);
            self.stamps.push(is_repeat, second, &line.model, usd);
        }
    }

    fn read_run(&mut self, line: &[u8], context: &Context<'_>) {
        if let Some(line) = RunLine::parse(line) {
            let day = context.day(moment(&self.last_time));
            self.run = Some(Run {
                start: line.start,
                day,
                models: line.models,
            });
        }
    }

    /// Codex reports the totals of the session, so a request is what they
    /// grew by; the same totals again are no request.
    fn read_codex(&mut self, line: &[u8], context: &Context<'_>) {
        match CodexLine::parse(line) {
            Some(CodexLine::Session(id)) if !id.is_empty() => self.session = id.into_owned(),
            Some(CodexLine::Turn(model)) if !model.is_empty() => self.model = model.into_owned(),
            Some(CodexLine::Totals(time, totals)) => {
                let grown = self.growth(totals);
                if grown != Tokens::default() {
                    self.claim_session("", context);
                    let model = std::mem::take(&mut self.model);
                    let price = price_of(Vendor::Codex, &model, &grown, 1.0);
                    self.count("", &context.day(moment(&time)), &model, &grown, price);
                    self.model = model;
                }
            }
            _ => {}
        }
    }

    /// What the totals grew by; all of them when they began again.
    fn growth(&mut self, totals: Tokens) -> Tokens {
        let mut grown = totals;
        grown.subtract(&self.totals);
        self.totals = totals;
        let shrank = grown.input < 0 || grown.cache_read < 0 || grown.output < 0;
        if shrank { totals } else { grown }
    }

    fn read_gateway(&mut self, line: &[u8], context: &Context<'_>) {
        let Some(line) = GatewayLine::parse(line) else {
            return;
        };
        "gateway".clone_into(&mut self.session);
        let price = line
            .usd
            .or_else(|| price_of(Vendor::Claude, &line.model, &line.tokens, 1.0));
        self.count(
            "",
            &context.day(moment(&line.time)),
            &line.model,
            &line.tokens,
            price,
        );
    }

    /// The session of a file is the first one it names, else its own name.
    fn claim_session(&mut self, id: &str, context: &Context<'_>) {
        if self.session.is_empty() {
            let id = if id.is_empty() { context.name } else { id };
            id.clone_into(&mut self.session);
        }
    }

    /// Adds one request to its row.
    fn count(&mut self, id: &str, day: &str, model: &str, tokens: &Tokens, price: Option<f64>) {
        if !id.is_empty() && id == self.last.id {
            self.uncount_last();
        }
        let key = [day, model].join("|");
        let all = || tokens.prompt().wrapping_add(tokens.output);
        let unpriced = if price.is_some() { 0 } else { all() };
        let usd = price.unwrap_or(0.0);
        let row = self.rows.entry(key.clone()).or_insert_with(|| Row {
            day: day.to_owned(),
            model: model.to_owned(),
            ..Row::default()
        });
        row.requests = row.requests.wrapping_add(1);
        row.tokens.add(tokens);
        row.usd += usd;
        row.unpriced = row.unpriced.wrapping_add(unpriced);
        self.last = Last {
            id: id.to_owned(),
            key,
            tokens: *tokens,
            usd,
            unpriced,
        };
    }

    fn uncount_last(&mut self) {
        if let Some(row) = self.rows.get_mut(&self.last.key) {
            row.requests = row.requests.wrapping_sub(1);
            row.tokens.subtract(&self.last.tokens);
            row.usd -= self.last.usd;
            row.unpriced = row.unpriced.wrapping_sub(self.last.unpriced);
        }
    }
}

#[cfg(test)]
#[path = "ledger_tests.rs"]
mod tests;
