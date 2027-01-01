// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `dot ai cost show`: what agent sessions cost, in all, per agent, host,
//! day, model or session, or for one session.
//!
//! `--json` prints `ai/cost-report.v1`
//! (`schemas/cli/ai-cost-report.v1.schema.json`); `--tsv` prints a key, a tab
//! and the cost for each row, for `dot ai status`; `--spend AGENT/SESSION`
//! prints today's cost and that session's, for the budget check
//! (`dot-policy`), and how many tokens in them have no price; `--runs` says how the runs in the run log went.

mod index;
mod ledger;
mod options;
mod report;
mod runs;
mod session;
mod store;
mod usage;

pub use index::Places;
#[cfg(any(test, fuzzing))]
pub(crate) use index::count_lines;
#[cfg(any(test, fuzzing))]
pub use store::rewrite_index;

use crate::environment::Environment;
use crate::format::fixed;
use crate::zone::Zone;
use index::{MAX_DAYS, Window};
use options::{Options, USAGE};
use report::Report;
use session::Session;
use std::io::{ErrorKind, Write};
use std::path::Path;
use std::thread;

/// Runs `cost` and writes the report to `out`.
///
/// # Errors
///
/// What is wrong, in words for the user: an option, a session that is not
/// there or not the only one, or a report that cannot be written.
pub fn run(
    arguments: &[String],
    environment: &Environment,
    out: &mut dyn Write,
) -> Result<(), String> {
    let options = Options::parse(arguments).ok_or(USAGE)?;
    let text = text_of(&options, &Places::of(environment), environment)?;
    match out.write_all(text.as_bytes()).and_then(|()| out.flush()) {
        // The reader has what it wanted: `dot ai cost show | head -1`.
        Err(e) if e.kind() != ErrorKind::BrokenPipe => Err(crate::environment::reason(&e)),
        _ => Ok(()),
    }
}

/// The report the options ask for.
fn text_of(
    options: &Options,
    places: &Places,
    environment: &Environment,
) -> Result<String, String> {
    let (zone, now) = (environment.zone(), environment.now_seconds());
    let days = options.days.min(MAX_DAYS);
    let from = zone.date(zone.days_after(now, 1 - days));
    let read_runs = || runs::read(environment, &places.runs, &from, &zone);
    if options.runs && !options.json {
        return Ok(read_runs().text(options.days));
    }
    // As many whole days before now is before the first of them began.
    let window = Window { now, days };
    let sessions = read_sessions(places, environment, window, &from, &zone);
    if !options.spend.is_empty() {
        let today = zone.date(now);
        return Ok(spend_text(&sessions, &options.spend, &today, &from));
    }
    let one = match options.session.as_str() {
        "" => None,
        name => Some(session_named(&sessions, name)?),
    };
    let mut report = Report::new(options, now, environment);
    one.inspect(|one| report.name_session(one));
    report.count(one.map_or(&sessions, std::slice::from_ref), &from);
    report.print(options, read_runs)
}

/// Every session of the window; the run log is read beside the transcripts.
fn read_sessions(
    places: &Places,
    environment: &Environment,
    window: Window,
    from: &str,
    zone: &Zone,
) -> Vec<Session> {
    let (ledgers, logged) = thread::scope(|scope| {
        let log: &Path = &places.runs;
        let logged = scope.spawn(|| session::logged_sessions(environment, log, from, zone));
        (
            index::update(places, window, zone),
            logged.join().unwrap_or_default(),
        )
    });
    let mut sessions = session::sessions_of(&ledgers);
    sessions.extend(logged);
    sessions
}

/// Today's cost of all sessions, and the cost of the one that is named. The
/// tokens in either that have no price are said, when there are any: they
/// cost nothing here, so no budget would notice them.
fn spend_text(sessions: &[Session], name: &str, today: &str, from: &str) -> String {
    let (mut day, mut own, mut unpriced) = (0.0, 0.0, 0_i64);
    for session in sessions {
        let is_named = session.key() == name;
        for row in session.rows.values() {
            let (is_today, is_own) = (row.day == today, is_named && *row.day >= *from);
            if is_today {
                day += row.usd;
            }
            if is_own {
                own += row.usd;
            }
            if is_today || is_own {
                unpriced = unpriced.wrapping_add(row.unpriced);
            }
        }
    }
    let without_price = if unpriced > 0 {
        format!("unpriced\t{unpriced}\n")
    } else {
        String::new()
    };
    let (day, own) = (fixed(day, 6), fixed(own, 6));
    format!("today\t{day}\nsession\t{own}\n{without_price}")
}

/// The one session whose id is `id`, or begins with it.
fn session_named<'a>(sessions: &'a [Session], id: &str) -> Result<&'a Session, String> {
    if let Some(exact) = sessions.iter().find(|session| session.id == id) {
        return Ok(exact);
    }
    let hits: Vec<&Session> = sessions.iter().filter(|s| s.id.starts_with(id)).collect();
    match hits[..] {
        [] => Err(format!("no session {id} in the transcripts read")),
        [one] => Ok(one),
        _ => Err(format!(
            "{id} matches {} sessions: give more of the id",
            hits.len()
        )),
    }
}

#[cfg(test)]
mod testing;
#[cfg(test)]
mod tests;
