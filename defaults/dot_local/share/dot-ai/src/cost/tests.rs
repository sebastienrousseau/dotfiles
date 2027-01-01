// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The reports, as they are printed.

use super::testing::{Home, answer, codex_line, count};
use crate::json::Value;

const M: i64 = 1_000_000;

/// Two Claude sessions on two days, and one of Codex.
fn home_of_three() -> Home {
    let home = Home::new();
    let (opus, sonnet) = ("claude-opus-5-5", "claude-sonnet-5-5");
    home.claude(
        "p/aaaa1111-0000",
        &[
            answer(
                "aaaa1111-0000",
                "m1",
                opus,
                "2026-11-08T10:00:00Z",
                [M, 0, 0, 0, 0],
            ),
            answer(
                "aaaa1111-0000",
                "m2",
                sonnet,
                "2026-11-09T10:00:00Z",
                [0, 0, 0, 0, M],
            ),
        ],
    );
    home.claude(
        "q/bbbb2222-0000",
        &[
            answer(
                "bbbb2222-0000",
                "m1",
                opus,
                "2026-11-09T11:00:00Z",
                [0, 0, 0, 0, 100_000],
            ),
            answer(
                "bbbb2222-0000",
                "m2",
                "claude-opus-9",
                "2026-11-09T11:00:01Z",
                [500, 0, 0, 0, 500],
            ),
        ],
    );
    home.codex(
        "2026/11/09",
        "rollout-x-th-1",
        &[
            codex_line("session_meta", r#"{"id":"th-1"}"#),
            codex_line("turn_context", r#"{"model":"gpt-5.5"}"#),
            count("2026-11-09T08:00:05Z", [100_000, 0, 0]),
        ],
    );
    home
}

#[test]
fn a_report_by_agent_is_a_table_with_its_total() {
    let want = "\
AGENT                SESSIONS  REQUESTS     INPUT    OUTPUT        COST
claude                      2         4      1.0M      1.1M     $16.00+
codex                       1         1      100k         0       $0.50
total                       3         5      1.1M      1.1M     $16.50+

Over the last 30 days, at API list prices: on a subscription, what the tokens would cost, not a bill.
1000 tokens on models with no price: claude-opus-9
";
    assert_eq!(home_of_three().report("").unwrap(), want);
}

#[test]
fn a_report_has_a_row_for_each_thing_it_is_by() {
    let home = home_of_three();
    let tsv = |words: &str| home.report(&format!("{words} --tsv")).unwrap();
    assert_eq!(
        tsv("--by day"),
        "2026-11-09\t12.500000\n2026-11-08\t4.000000\n"
    );
    assert_eq!(tsv("--by day --days 1"), "2026-11-09\t12.500000\n");
    assert_eq!(tsv("--by host"), "box\t16.500000\n");
    assert_eq!(
        tsv("--by model"),
        "claude-sonnet-5-5\t10.000000\nclaude-opus-5-5\t6.000000\ngpt-5.5\t0.500000\n"
    );
    assert_eq!(
        tsv("--by session"),
        "claude/aaaa1111-0000\t14.000000\nclaude/bbbb2222-0000\t2.000000\ncodex/th-1\t0.500000\n"
    );
}

#[test]
fn a_session_is_found_by_the_beginning_of_its_id() {
    let home = home_of_three();
    let text = home.report("--session aaaa1111").unwrap();
    assert!(
        text.starts_with("Session aaaa1111-0000 (claude), last 30 days\n\nMODEL "),
        "{text}"
    );
    assert!(text.contains("$14.00") && !text.contains("bbbb"), "{text}");
    let error = |words| home.report(words).unwrap_err();
    assert_eq!(
        error("--session zzzz"),
        "no session zzzz in the transcripts read"
    );
    let line = answer(
        "aaaa",
        "m1",
        "claude-opus-5-5",
        "2026-11-09T10:00:00Z",
        [1, 0, 0, 0, 0],
    );
    home.claude("p/x", &[line.clone(), line.replace("aaaa", "aaaa9")]);
    home.claude("p/y", &[line.replace("aaaa", "aaaa9")]);
    assert_eq!(
        error("--session aaa"),
        "aaa matches 3 sessions: give more of the id"
    );
    // An id that is also the beginning of others names its own session.
    assert!(
        home.report("--session aaaa")
            .unwrap()
            .starts_with("Session aaaa (")
    );
}

#[test]
fn a_report_as_json_is_the_one_the_schema_is_checked_with() {
    let text = home_of_three().report("--by session --json").unwrap();
    let ours = Value::parse(&text).unwrap();
    // tests/unit/dot-cli/test_cost_report_schema.py checks this file.
    let golden = Value::parse(include_str!("../../tests/data/cost-report.json")).unwrap();
    assert_same(&golden, &ours);
    assert_same(&ours, &golden);
}

/// Each member of `want` is in `got`, in whatever order.
fn assert_same(want: &Value, got: &Value) {
    if want.members().is_empty() && want.items().is_empty() {
        assert_eq!(want, got);
    }
    for (name, value) in want.members() {
        assert_same(value, got.get(name));
    }
    assert_eq!(want.items().len(), got.items().len());
    want.items()
        .iter()
        .zip(got.items())
        .for_each(|(want, got)| assert_same(want, got));
}

#[test]
fn a_report_of_one_session_names_it_in_its_json() {
    let text = home_of_three().report("--session th-1 --json").unwrap();
    let v = Value::parse(&text).unwrap();
    assert_eq!(
        (v.at("session").as_str(), v.at("agent").as_str()),
        ("th-1", "codex")
    );
    assert_eq!(
        (v.at("by").as_str(), v.at("rows").items().len()),
        ("model", 1)
    );
    assert!(v.at("runs").is_null());
}

#[test]
fn a_report_without_usage_says_so() {
    let home = Home::new();
    assert_eq!(
        home.report("").unwrap(),
        "No agent usage in the last 30 days.\n"
    );
    assert_eq!(
        home.report("--days 1").unwrap(),
        "No agent usage in the last 1 day.\n"
    );
    assert!(
        home.report("--json")
            .unwrap()
            .contains(r#""rows":[],"total":{"sessions":0,"#)
    );
    assert_eq!(home.report("--tsv").unwrap(), "");
}

#[test]
fn what_was_spent_is_todays_and_the_sessions() {
    let home = home_of_three();
    let spent = home.report("--spend claude/aaaa1111-0000").unwrap();
    assert_eq!(
        spent,
        "today\t12.500000\nsession\t14.000000\nunpriced\t1000\n"
    );
    let spent = home.report("--spend codex/nobody").unwrap();
    assert_eq!(
        spent,
        "today\t12.500000\nsession\t0.000000\nunpriced\t1000\n"
    );
}

#[test]
fn tokens_without_a_price_are_told_where_they_would_count() {
    let used = |session: &str, day: &str, model: &str| {
        answer(
            session,
            "m1",
            model,
            &format!("{day}T10:00:00Z"),
            [300, 0, 0, 0, 4],
        )
    };
    let home = Home::new();
    home.claude("p/old", &[used("old", "2026-11-08", "claude-opus-9")]);
    home.claude("p/new", &[used("new", "2026-11-09", "claude-opus-5-5")]);
    let told = |name: &str| {
        let text = home.report(&format!("--spend {name}")).unwrap();
        text.split_once("unpriced")
            .map(|(_, tokens)| tokens.to_owned())
    };
    assert_eq!(told("claude/new"), None, "yesterday, in another session");
    assert_eq!(told("claude/old").as_deref(), Some("\t304\n"));
}

#[test]
fn a_name_from_a_transcript_never_acts_on_the_terminal() {
    let home = Home::new();
    let line = answer(
        "i\\u001bd",
        "m1",
        "a\\u001b]0;x\\u0007\\n",
        "2026-11-09T10:00:00Z",
        [1, 0, 0, 0, 1],
    );
    let priced = answer(
        "i\\u001bd",
        "m2",
        "claude-opus-5-5",
        "2026-11-09T10:00:00Z",
        [1, 0, 0, 0, 1],
    );
    home.claude("p/x", &[line, priced]);
    for words in [
        "--by model",
        "--by session",
        "--by session --tsv",
        "--session i",
        "--json",
    ] {
        let text = home.report(words).unwrap();
        assert!(!text.contains(['\x1b', '\x07']), "{words}: {text:?}");
        assert!(
            text.contains(if words == "--json" {
                "\\u001b"
            } else {
                "\u{FFFD}"
            }),
            "{text}"
        );
    }
}

#[test]
fn a_cost_without_end_is_no_json() {
    let home = Home::new();
    let line = r#"{"time":"2026-11-09T10:00:00Z","model":"m","cost_usd":1.7e308}"#.to_owned();
    home.gateway("usage", &[line.clone(), line]);
    assert_eq!(
        home.report("--json").unwrap_err(),
        "json: unsupported value: +Inf"
    );
    assert!(home.report("").unwrap().contains("$+Inf"));
}

struct Closed(std::io::ErrorKind);

impl std::io::Write for Closed {
    fn write(&mut self, _: &[u8]) -> std::io::Result<usize> {
        Err(self.0.into())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

#[test]
fn a_reader_that_left_is_no_error_and_a_full_disk_is() {
    use std::io::ErrorKind;
    let home = Home::new();
    let environment = home.environment();
    let write = |kind| super::run(&[], &environment, &mut Closed(kind));
    assert_eq!(write(ErrorKind::BrokenPipe), Ok(()));
    assert!(write(ErrorKind::StorageFull).is_err());
}

const RUNS: &str = "ts, delegate, project, exit_code, timed_out, wrote_nothing, files_changed, \
duration_secs, cost_usd";

/// A run log with these columns and rows.
fn home_with_runs(columns: &str, rows: &[&str]) -> Home {
    let home = Home::new();
    let mut sql = format!("CREATE TABLE runs (id INTEGER PRIMARY KEY AUTOINCREMENT, {columns});");
    for row in rows {
        sql += &["INSERT INTO runs (", columns, ") VALUES (", row, ");"].concat();
    }
    home.runs(&sql);
    home
}

fn home_of_runs() -> Home {
    home_with_runs(
        RUNS,
        &[
            "'2026-11-09T08:00:00Z', 'vibe', 'site', 0, 0, 0, 3, 10, 0.25",
            "'2026-11-09T09:00:00Z', 'vibe', 'a|b'||char(10)||'c', 2, 0, 1, 0, 20, 0.05",
            "'2026-11-09T09:30:00Z', 'vibe', 'site', 124, 1, 0, 1, 60, 0",
            "'2026-11-09T09:45:00Z', 'claude', 'site', 0, 0, 0, 0, 4.5, 0",
            "'2026-09-01T09:00:00Z', 'vibe', 'old', 1, 0, 0, 9, 1, 9",
            "'2026-10-10T09:00:00Z', 'vibe', 'old', 1, 0, 0, 9, 1, 9",
            "'2027 is no time', 'vibe', 'x', 1, 0, 0, 9, 1, 9",
            "'2026-11-09T09:00:00Z', 'a b', 'x', 1, 0, 0, 9, 1, 9",
        ],
    )
}

#[test]
fn a_report_of_runs_says_how_they_went() {
    let want = "\
AGENT            RUNS  FAILED  TIMEOUT  NO EDIT   FILES   AVERAGE     LOGGED
vibe                3       2        1        1       4     30.0s      $0.30
claude              1       0        0        0       0      4.5s      $0.00

Latest runs that failed:
  2026-11-09 09:30  vibe           timed out     60.0s  site
  2026-11-09 09:00  vibe           exit 2        20.0s  a|b c

From the run log, over the last 30 days. LOGGED is the cost the agent's launcher wrote down.
";
    assert_eq!(home_of_runs().report("--runs").unwrap(), want);
}

#[test]
fn a_report_of_runs_has_its_place_in_the_json() {
    let home = home_of_runs();
    // This log lacks the columns a cost report needs: it has no sessions.
    let v = Value::parse(&home.report("--runs --json").unwrap()).unwrap();
    assert_eq!(
        v.at("runs.agents.0").to_string(),
        r#"{"agent":"vibe","runs":3,"failed":2,"timed_out":1,"wrote_nothing":1,"files_changed":4,"seconds":90,"cost_usd":0.3}"#
    );
    assert_eq!(
        v.at("runs.failed.1").to_string(),
        r#"{"time":"2026-11-09T09:00:00Z","agent":"vibe","project":"a|b c","exit":2,"timed_out":false,"seconds":20}"#
    );
}

#[test]
fn a_run_log_of_an_older_dot_lacks_columns_that_read_as_nothing() {
    let columns = "ts, delegate, project, exit_code, duration_secs";
    let home = home_with_runs(columns, &["'2026-11-09T09:00:00Z', 'kimi', 'p', 1, 2"]);
    let v = Value::parse(&home.report("--runs --json").unwrap()).unwrap();
    assert_eq!(v.at("runs.agents.0.failed").as_u64(), Some(1));
    assert_eq!(v.at("runs.agents.0.files_changed").as_u64(), Some(0));
    assert!(!v.at("runs.failed.0.timed_out").is_true());
}

#[test]
fn only_the_ten_latest_failures_are_shown() {
    let rows: Vec<String> = (10..22)
        .map(|m| format!("'2026-11-09T09:{m}:00Z', 'vibe', 'p', 1, 1"))
        .collect();
    let rows: Vec<&str> = rows.iter().map(String::as_str).collect();
    let home = home_with_runs("ts, delegate, project, exit_code, duration_secs", &rows);
    let text = home.report("--runs").unwrap();
    let failures: Vec<&str> = text
        .lines()
        .filter(|line| line.contains("exit 1"))
        .collect();
    assert_eq!(failures.len(), 10);
    assert!(failures[0].starts_with("  2026-11-09 09:21"));
    assert!(text.contains("vibe               12      12"));
}

#[test]
fn no_runs_are_said_to_be_none() {
    let text = Home::new().report("--runs --days 1").unwrap();
    assert_eq!(text, "No runs in the run log in the last 1 day.\n");
}

#[test]
fn a_model_without_a_price_is_never_shown_as_free() {
    let home = Home::new();
    let line = answer(
        "s1",
        "m1",
        "claude-opus-9",
        "2026-11-09T10:00:00Z",
        [500, 0, 0, 0, 500],
    );
    home.claude("p/s1", &[line]);
    for by in ["agent", "host", "day", "model", "session"] {
        let text = home.report(&format!("--by {by}")).unwrap();
        assert!(!text.contains("$0.00"), "{text}");
        assert_eq!(text.matches("no price").count(), 3, "{text}");
        assert!(text.ends_with("no price: claude-opus-9\n"), "{text}");
        assert_eq!(home.report(&format!("--by {by} --tsv")).unwrap(), "");
    }
    let json = home.report("--json").unwrap();
    assert!(json.contains(r#""unpriced_tokens":1000}"#), "{json}");
}

#[test]
fn a_row_that_is_no_run_is_not_counted() {
    let zone = crate::zone::Zone::default();
    let mut runs = super::runs::Runs::default();
    let time = "2026-11-09T10:00:00Z";
    for row in [
        String::new(),
        "a|b".to_owned(),
        "late|vibe|0|0|0|1|2|3|shop".to_owned(),
        format!("{time}|--x|0|0|0|1|2|3|shop"),
        "2026-11-07T10:00:00Z|vibe|0|0|0|1|2|3|shop".to_owned(),
    ] {
        assert_eq!(runs.count(&row, "2026-11-08", &zone), None, "{row}");
    }
    let row = format!("{time}|vibe|0|0|0|1|2|3|a|b");
    assert_eq!(runs.count(&row, "2026-11-08", &zone), Some(()));
    assert_eq!(runs.agents.len(), 1);
}

#[test]
fn a_report_of_one_day_has_all_of_that_day() {
    let home = Home::new();
    let line = |id, time| answer("s", id, "claude-opus-5-5", time, [M, 0, 0, 0, 0]);
    let path = home.claude(
        "p/s",
        &[
            line("a", "2026-11-08T23:59:59Z"),
            line("b", "2026-11-09T00:00:00Z"),
        ],
    );
    crate::test_folder::set_written(&path, super::testing::NOW - 12 * 3600);
    let text = home.report("--days 1").unwrap();
    assert!(text.contains("$4.00"), "{text}");
    assert!(!text.contains("no price"), "every model has one: {text}");
}

#[test]
fn runs_of_the_first_day_of_the_window_count() {
    let zone = crate::zone::Zone::default();
    let mut runs = super::runs::Runs::default();
    let row = "2026-11-08T00:00:00Z|vibe|0|0|0|1|2|3|shop";
    assert_eq!(runs.count(row, "2026-11-08", &zone), Some(()));
    assert_eq!(runs.count(row, "2026-11-09", &zone), None);
}
