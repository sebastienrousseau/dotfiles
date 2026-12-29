// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A cost report: its rows, as a table, as lines for programs and as JSON.

use super::ledger::Row;
use super::options::{By, Options};
use super::runs::Runs;
use super::session::Session;
use crate::calendar::rfc3339;
use crate::environment::Environment;
use crate::format::{cell, fixed, money, short_count, span_text};
use crate::json_text::JsonText;
use crate::sanitise::one_line;
use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet};
use std::fmt::Write;

/// What the requests of a row, or of all rows, come to.
#[derive(Debug, Default)]
pub(crate) struct Sum {
    sessions: i64,
    requests: i64,
    /// All input tokens: uncached, cache writes and cache reads.
    input: i64,
    cache_read: i64,
    cache_write: i64,
    output: i64,
    usd: f64,
    unpriced: i64,
    /// The place of the last session counted: its rows come one after another.
    last: Option<usize>,
}

impl Sum {
    fn add(&mut self, session: usize, row: &Row) {
        if self.last != Some(session) {
            self.last = Some(session);
            self.sessions += 1;
        }
        self.usd += row.usd;
        let tokens = &row.tokens;
        let written = tokens.cache_write_5m.wrapping_add(tokens.cache_write_1h);
        for (to, more) in [
            (&mut self.requests, row.requests),
            (&mut self.input, tokens.prompt()),
            (&mut self.cache_read, tokens.cache_read),
            (&mut self.cache_write, written),
            (&mut self.output, tokens.output),
            (&mut self.unpriced, row.unpriced),
        ] {
            *to = to.wrapping_add(more);
        }
    }

    fn write_line(&self, out: &mut String, name: &str) {
        let counts = [self.sessions.to_string(), short_count(self.requests)];
        let tokens = [short_count(self.input), short_count(self.output)];
        write_columns(
            out,
            name,
            [&counts[0], &counts[1], &tokens[0], &tokens[1], &self.cost()],
        );
    }

    /// The cost, and never as if it were all when a model has no price.
    fn cost(&self) -> String {
        match (self.unpriced > 0, self.usd > 0.0) {
            (false, _) => money(self.usd),
            (true, true) => format!("{}+", money(self.usd)),
            (true, false) => "no price".to_owned(),
        }
    }

    fn write_json(&self, j: &mut JsonText, key: &str) {
        j.begin('{');
        if !key.is_empty() {
            j.name("key").string(key);
        }
        j.name("sessions")
            .plain(self.sessions)
            .name("requests")
            .plain(self.requests);
        j.name("input_tokens")
            .plain(self.input)
            .name("cache_read_tokens")
            .plain(self.cache_read);
        j.name("cache_write_tokens").plain(self.cache_write);
        j.name("output_tokens")
            .plain(self.output)
            .name("cost_usd")
            .float(self.usd);
        j.name("unpriced_tokens").plain(self.unpriced).end('}');
    }
}

fn write_columns(out: &mut String, name: &str, cells: [&str; 5]) {
    let [sessions, requests, input, output, cost] = cells;
    let _ = writeln!(
        out,
        "{name:<20} {sessions:>8} {requests:>9} {input:>9} {output:>9} {cost:>11}"
    );
}

/// A report.
#[derive(Debug)]
pub(crate) struct Report {
    by: By,
    days: i64,
    host: String,
    generated: String,
    /// The agent and the id of the one session it is about.
    session: Option<(String, String)>,
    rows: Vec<(String, Sum)>,
    total: Sum,
    /// The models that have no price.
    unpriced: BTreeSet<String>,
}

impl Report {
    pub(crate) fn new(options: &Options, now: i64, environment: &Environment) -> Self {
        // Off Linux the host's name takes a program to find: only when shown.
        let is_shown = options.json || options.by == By::Host;
        Self {
            by: options.by,
            days: options.days,
            host: if is_shown {
                environment.host()
            } else {
                String::new()
            },
            generated: rfc3339(now, 0),
            session: None,
            rows: Vec::new(),
            total: Sum::default(),
            unpriced: BTreeSet::new(),
        }
    }

    /// The report in the form that was asked for; only JSON has the runs.
    pub(crate) fn print(
        &self,
        options: &Options,
        read_runs: impl FnOnce() -> Runs,
    ) -> Result<String, String> {
        if options.tsv {
            return Ok(self.tsv());
        }
        if !options.json {
            return Ok(self.text());
        }
        let runs = options.runs.then(read_runs);
        self.json(runs.as_ref())
    }

    pub(crate) fn name_session(&mut self, session: &Session) {
        self.session = Some((session.agent.clone(), session.id.clone()));
    }

    fn key(&self, session: &Session, row: &Row) -> String {
        match self.by {
            By::Agent => session.agent.clone(),
            By::Host => self.host.clone(),
            By::Day => row.day.clone(),
            By::Model => row.model.clone(),
            By::Session => session.key(),
        }
    }

    /// Counts each row on or after the day `from`.
    pub(crate) fn count(&mut self, sessions: &[Session], from: &str) {
        let mut groups: BTreeMap<String, Sum> = BTreeMap::new();
        for (place, session) in sessions.iter().enumerate() {
            for row in session.rows.values().filter(|row| *row.day >= *from) {
                groups
                    .entry(self.key(session, row))
                    .or_default()
                    .add(place, row);
                self.total.add(place, row);
                if row.unpriced > 0 {
                    self.unpriced.insert(row.model.clone());
                }
            }
        }
        self.rows = groups.into_iter().collect();
        self.sort();
    }

    /// Days newest first; all else costliest first, then by name.
    fn sort(&mut self) {
        if self.by == By::Day {
            self.rows.reverse();
        } else {
            self.rows
                .sort_by(|(_, a), (_, b)| b.usd.partial_cmp(&a.usd).unwrap_or(Ordering::Equal));
        }
    }

    /// A key and its cost on each line. One that has no price at all is left
    /// out: a program that reads this would take 0 for the cost.
    fn tsv(&self) -> String {
        let is_known = |(_, sum): &&(String, Sum)| sum.unpriced <= 0 || sum.usd > 0.0;
        let line =
            |(key, sum): &(String, Sum)| format!("{}\t{}\n", one_line(key), fixed(sum.usd, 6));
        self.rows.iter().filter(is_known).map(line).collect()
    }

    fn text(&self) -> String {
        let span = span_text(self.days);
        if self.rows.is_empty() {
            return format!("No agent usage in the {span}.\n");
        }
        let mut out = String::new();
        if let Some((agent, id)) = &self.session {
            let _ = writeln!(
                out,
                "Session {} ({}), {span}\n",
                one_line(id),
                one_line(agent)
            );
        }
        let heads = ["SESSIONS", "REQUESTS", "INPUT", "OUTPUT", "COST"];
        write_columns(&mut out, &self.by.name().to_uppercase(), heads);
        for (key, sum) in &self.rows {
            sum.write_line(&mut out, &cell(key, 20));
        }
        self.total.write_line(&mut out, "total");
        let _ = writeln!(
            out,
            "\nOver the {span}, at API list prices: on a subscription, what the tokens would cost, \
             not a bill."
        );
        if self.total.unpriced > 0 {
            let models: Vec<String> = self.unpriced.iter().map(|model| one_line(model)).collect();
            let (tokens, models) = (self.total.unpriced, models.join(", "));
            let _ = writeln!(out, "{tokens} tokens on models with no price: {models}");
        }
        out
    }

    /// The report as `ai/cost-report.v1`.
    fn json(&self, runs: Option<&Runs>) -> Result<String, String> {
        let mut j = JsonText::default();
        j.begin('{').name("schema").string("ai/cost-report.v1");
        j.name("generated")
            .string(&self.generated)
            .name("host")
            .string(&self.host);
        j.name("days")
            .plain(self.days)
            .name("by")
            .string(self.by.name());
        if let Some((agent, id)) = &self.session {
            j.name("session").string(id).name("agent").string(agent);
        }
        j.name("rows").begin('[');
        for (key, sum) in &self.rows {
            sum.write_json(&mut j, key);
        }
        j.end(']').name("total");
        self.total.write_json(&mut j, "");
        j.name("unpriced_models").begin('[');
        for model in &self.unpriced {
            j.string(model);
        }
        j.end(']');
        if let Some(runs) = runs {
            j.name("runs");
            runs.write_json(&mut j);
        }
        j.end('}');
        let text = j.finish();
        text.map(|t| t + "\n")
            .map_err(|n| format!("json: unsupported value: {}", go_name(n)))
    }
}

/// A number JSON cannot hold, as Go names it.
fn go_name(n: f64) -> String {
    fixed(n, 0)
}
