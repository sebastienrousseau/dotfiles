// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What each session cost: the ledgers of its files together, with what
//! Claude Code reported beyond them, and the runs other agents logged.
//!
//! A transcript does not log every request a session makes, so its price can
//! be too low: on one long session with many agents it came to $232 of the
//! $374 Claude Code reported. Claude Code writes what its current run cost,
//! per model. Where that is more than the transcripts show for the same run,
//! the difference counts too, on that day, with no requests or tokens.

use super::ledger::{Ledger, Row, Run, Stamp};
use super::store::Ledgers;
use crate::calendar::moment;
use crate::environment::Environment;
use crate::format::whole_number;
use crate::prices::Tokens;
use crate::runlog;
use crate::zone::Zone;
use std::borrow::Cow;
use std::collections::BTreeMap;
use std::path::Path;

/// One session.
#[derive(Debug, Clone, PartialEq, Default)]
pub(crate) struct Session {
    pub agent: String,
    pub id: String,
    /// By day and model.
    pub rows: BTreeMap<(String, String), Row>,
}

impl Session {
    /// The name in reports.
    pub(crate) fn key(&self) -> String {
        [self.agent.as_str(), &self.id].join("/")
    }

    fn add(&mut self, more: &Row) {
        let key = (more.day.clone(), more.model.clone());
        let row = self.rows.entry(key).or_insert_with(|| Row {
            day: more.day.clone(),
            model: more.model.clone(),
            ..Row::default()
        });
        row.add(more);
    }

    /// Adds what `run` cost beyond the requests its files logged.
    fn add_unlogged(&mut self, run: &Run, files: &[&Ledger]) {
        let mut logged: BTreeMap<&str, f64> = BTreeMap::new();
        let stamps: Vec<Cow<'_, [Stamp]>> = files.iter().map(|file| file.stamps.list()).collect();
        for stamp in stamps
            .iter()
            .flat_map(|list| list.iter())
            .filter(|s| s.second >= run.start)
        {
            *logged.entry(&stamp.model).or_default() += stamp.usd;
        }
        for (model, reported) in &run.models {
            let usd = reported - logged.get(model.as_str()).unwrap_or(&0.0);
            if usd > 1e-6 {
                let (day, model) = (run.day.clone(), model.clone());
                self.add(&Row {
                    day,
                    model,
                    usd,
                    ..Row::default()
                });
            }
        }
    }
}

/// The sessions of the ledgers. A Claude session's subagents have files of
/// their own; a file without a request has no session.
pub(crate) fn sessions_of(ledgers: &Ledgers) -> Vec<Session> {
    let mut files: BTreeMap<(&str, &str), Vec<&Ledger>> = BTreeMap::new();
    for ledger in ledgers.values().filter(|ledger| !ledger.session.is_empty()) {
        files
            .entry((ledger.source.name(), &ledger.session))
            .or_default()
            .push(ledger);
    }
    let merge = |((agent, id), files): ((&str, &str), Vec<&Ledger>)| {
        let mut session = Session {
            agent: agent.to_owned(),
            id: id.to_owned(),
            rows: BTreeMap::new(),
        };
        files
            .iter()
            .flat_map(|file| file.rows.values())
            .for_each(|row| session.add(row));
        for run in files.iter().filter_map(|file| file.run.as_ref()) {
            session.add_unlogged(run, &files);
        }
        session
    };
    files.into_iter().map(merge).collect()
}

/// The runs of other agents from `from` (a local day) on, each a session of
/// its own. Claude and Codex runs are left out: their transcripts are read.
pub(crate) fn logged_sessions(
    environment: &Environment,
    log: &Path,
    from: &str,
    zone: &Zone,
) -> Vec<Session> {
    let query = format!(
        "SELECT id, ts, delegate, model, tokens_in, tokens_out, cost_usd FROM runs WHERE ts >= \
         '{}' AND delegate NOT IN ('claude', 'codex');",
        day_before(from, zone)
    );
    let rows = runlog::answer(environment, log, &query);
    rows.lines()
        .filter_map(|row| logged_session(row, from, zone))
        .collect()
}

/// The day before a local day, in UTC: early enough for each time zone.
pub(crate) fn day_before(from: &str, zone: &Zone) -> String {
    let midnight = moment(&format!("{from}T00:00:00Z")).map(|local| zone.moment(local));
    let before = midnight.map(|second| zone.days_after(second, -1));
    // A window that begins before the year 0 has no such day, and no limit.
    before.map_or_else(|| "0".to_owned(), |second| Zone::default().date(second))
}

/// One row, `id|ts|delegate|model|in|out|cost`.
fn logged_session(row: &str, from: &str, zone: &Zone) -> Option<Session> {
    let fields: Vec<&str> = row.split('|').collect();
    let [id, time, agent, model, input, output, usd] = fields[..] else {
        return None;
    };
    let day = zone.date(moment(time)?);
    if !runlog::is_agent_name(agent) || *day < *from {
        return None;
    }
    let tokens = Tokens {
        input: whole_number(input),
        output: whole_number(output),
        ..Tokens::default()
    };
    let usd = usd.parse().unwrap_or(0.0);
    let mut session = Session {
        agent: agent.to_owned(),
        id: format!("run-{id}"),
        rows: BTreeMap::new(),
    };
    session.add(&Row {
        day,
        model: model.to_owned(),
        requests: 1,
        tokens,
        usd,
        unpriced: 0,
    });
    Some(session)
}

#[cfg(test)]
#[path = "session_tests.rs"]
mod tests;
