// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The runs of other agents, from the run log.

use super::super::testing::{Home, NOW};
use super::*;

const TABLE: &str = "CREATE TABLE runs (id INTEGER PRIMARY KEY AUTOINCREMENT, ts TEXT, delegate \
TEXT, model TEXT, tokens_in INTEGER, tokens_out INTEGER, cost_usd REAL);";

fn home_with(rows: &[&str]) -> Home {
    let home = Home::new();
    let insert = "INSERT INTO runs (ts, delegate, model, tokens_in, tokens_out, cost_usd) VALUES";
    let mut sql = TABLE.to_owned();
    for row in rows {
        sql += &[insert, " (", row, ");"].concat();
    }
    home.runs(&sql);
    home
}

#[test]
fn each_run_of_another_agent_is_a_session() {
    let home = home_with(&[
        "'2026-11-09T09:00:00Z', 'vibe', 'mistral', 1000, 200, 0.25",
        "'2026-11-09T09:30:00Z', 'vibe', 'mistral', 10, 2, 0.05",
        // Claude's and Codex's transcripts are read instead.
        "'2026-11-09T09:00:00Z', 'claude', 'claude', 0, 0, 9",
        "'2026-11-09T09:00:00Z', 'codex', 'gpt-5.5', 0, 0, 9",
        "'2026-11-09T09:00:00Z', 'a''b', 'm', 0, 0, 1",
    ]);
    let tsv = home.report("--by session --tsv").unwrap();
    assert_eq!(tsv, "vibe/run-1\t0.250000\nvibe/run-2\t0.050000\n");
    assert_eq!(
        home.report("--session run-1 --tsv").unwrap(),
        "mistral\t0.250000\n"
    );
}

#[test]
fn the_first_day_of_the_window_counts_and_the_one_before_does_not() {
    let home = home_with(&[
        "'2026-10-11T00:00:00Z', 'vibe', 'm', 0, 0, 0.01",
        "'2026-10-10T23:59:59Z', 'vibe', 'm', 0, 0, 0.02",
    ]);
    assert_eq!(home.report("--tsv").unwrap(), "vibe\t0.010000\n");
    assert_eq!(
        home.report("--tsv --days 2000000").unwrap(),
        "vibe\t0.030000\n"
    );
}

#[test]
fn a_row_that_is_no_run_is_passed_over() {
    let zone = Zone::default();
    for row in [
        "",
        "1|not a time|vibe|m|0|0|1",
        "1|2026-11-09T09:00:00Z|vibe|m|0|0",
        "1|2026-11-09T09:00:00Z|vibe|a|b|0|0|1",
        "1|2026-10-31T09:00:00Z|vibe|m|0|0|1",
        "1|2026-11-09T09:00:00Z|Vibe|m|0|0|1",
    ] {
        assert_eq!(logged_session(row, "2026-11-01", &zone), None, "{row}");
    }
    let odd = logged_session("1|2026-11-09T09:00:00Z|vibe|m|x||?", "2026-11-01", &zone).unwrap();
    assert_eq!(odd.rows.values().next().unwrap().tokens, Tokens::default());
}

#[test]
fn a_missing_log_has_no_sessions() {
    let home = Home::new();
    let log = home.places().runs;
    let sessions = logged_sessions(&home.environment(), &log, "2026-11-01", &Zone::default());
    assert_eq!(sessions, []);
}

#[test]
fn the_log_is_asked_from_the_day_before_in_every_zone() {
    let zone = Zone::default();
    assert_eq!(day_before("2026-03-01", &zone), "2026-02-28");
    assert_eq!(day_before("-0001-03-01", &zone), "0");
    assert_eq!(zone.date(i64::try_from(NOW).unwrap()), "2026-11-09");
}

#[test]
fn a_logged_run_has_its_tokens() {
    let row = "1|2026-11-09T09:00:00Z|vibe|m|10|2|0.5";
    let session = logged_session(row, "2026-11-01", &Zone::default()).unwrap();
    let tokens = session.rows.values().next().unwrap().tokens;
    assert_eq!((tokens.input, tokens.output), (10, 2));
}

#[test]
fn a_difference_too_small_to_tell_is_not_added() {
    for (usd, rows) in [(1e-6, 0), (2e-6, 1)] {
        let run = Run {
            models: [("m".to_owned(), usd)].into(),
            ..Run::default()
        };
        let mut session = Session::default();
        session.add_unlogged(&run, &[]);
        assert_eq!(session.rows.len(), rows, "{usd}");
    }
}
