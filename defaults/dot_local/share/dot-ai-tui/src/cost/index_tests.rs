// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What is counted, and what is read again.

use super::super::session::Session;
use super::super::testing::{
    Home, NOW, answer, append, assert_near, codex_line, count, row, run_state, total,
};
use super::*;
use crate::prices::Tokens;
use crate::test_folder::set_written;

const M: i64 = 1_000_000;
const OPUS: &str = "claude-opus-5-5";

/// One answer of Opus on November 9.
fn opus(session: &str, id: &str, time: &str, input: i64, output: i64) -> String {
    let time = format!("2026-11-09T{time}Z");
    answer(session, id, OPUS, &time, [input, 0, 0, 0, output])
}

/// A session of two days with two models and a subagent.
fn session_of_two_days() -> Session {
    let home = Home::new();
    let haiku = "claude-haiku-5-5";
    let sonnet = "claude-sonnet-5-5";
    home.claude(
        "-home-u-shop/s1",
        &[
            r#"{"type":"user","sessionId":"s1","message":{"content":"a prompt with \"usage\""}}"#
                .into(),
            answer(
                "s1",
                "m1",
                haiku,
                "2026-11-08T23:59:30Z",
                [2, 0, 20_454, 11_383, 4],
            ),
            // One message is logged once for each block, with its usage repeated.
            answer(
                "s1",
                "m2",
                sonnet,
                "2026-11-09T00:00:10Z",
                [1000, 0, 0, 0, 100],
            ),
            answer(
                "s1",
                "m2",
                sonnet,
                "2026-11-09T00:00:11Z",
                [1000, 0, 0, 0, 200],
            ),
            answer(
                "s1",
                "x",
                "<synthetic>",
                "2026-11-09T00:01:00Z",
                [9, 0, 0, 0, 9],
            ),
            "not json, with \"usage\"".into(),
        ],
    );
    // A subagent's transcript joins its session.
    home.claude(
        "-home-u-shop/s1/subagents/agent-a",
        &[answer(
            "s1",
            "m3",
            haiku,
            "2026-11-09T00:02:00Z",
            [M, 0, 0, 0, 0],
        )],
    );
    home.session("claude/s1")
}

#[test]
fn a_transcript_is_priced_per_day_and_model() {
    let (haiku, sonnet) = ("claude-haiku-5-5", "claude-sonnet-5-5");
    let session = session_of_two_days();
    assert_eq!(session.rows.len(), 3, "a synthetic message is no request");
    let first = row(&session, "2026-11-08", haiku);
    let tokens = Tokens {
        input: 2,
        cache_write_1h: 20_454,
        cache_read: 11_383,
        output: 4,
        ..Tokens::default()
    };
    assert_eq!((first.requests, first.tokens), (1, tokens));
    assert_near(0.004_206_83, first.usd);
    let repeated = row(&session, "2026-11-09", sonnet);
    assert_eq!((repeated.requests, repeated.tokens.output), (1, 200));
    assert_near(0.004, repeated.usd);
    assert_eq!(row(&session, "2026-11-09", haiku).requests, 1);
}

#[test]
fn a_repeated_message_replaces_its_cache_writes_too() {
    let home = Home::new();
    let written = |time, tokens| answer("s", "m1", "claude-new", time, [0, tokens, 0, 0, 0]);
    home.claude(
        "p/s",
        &[
            written("2026-11-09T10:00:00Z", 100),
            written("2026-11-09T10:00:01Z", 300),
        ],
    );
    // Deeper than a subagent's folder, nothing is a transcript.
    home.claude(
        "p/s/subagents/deeper/x",
        &[opus("s", "m9", "10:00:00", M, 0)],
    );
    let session = home.session("claude/s");
    let row = row(&session, "2026-11-09", "claude-new");
    assert_eq!(
        (row.tokens.cache_write_5m, row.requests, row.unpriced),
        (300, 1, 300)
    );
    assert_eq!(session.rows.len(), 1);
}

#[test]
fn a_line_without_a_session_or_time_takes_those_of_its_file() {
    let home = Home::new();
    let line = r#"{"type":"assistant","message":{"id":"m1","model":"claude-opus-5-5","usage":{"input_tokens":1000000,"speed":"fast","inference_geo":"us"}}}"#;
    let path = home.claude("p/named", &[line.into()]);
    set_written(&path, NOW - 26 * 3600);
    let session = home.session("claude/named");
    assert_near(4.0 * 2.0 * 1.1, row(&session, "2026-11-08", OPUS).usd);
}

#[test]
fn a_rollout_is_priced_by_what_its_totals_grew() {
    let home = Home::new();
    home.codex(
        "2026/11/09",
        "rollout-th-9",
        &[
            codex_line("session_meta", r#"{"id":"th-9","cwd":"/w/shop"}"#),
            codex_line("turn_context", r#"{"model":"gpt-5.5"}"#),
            count("2026-11-09T08:00:05Z", [100_000, 40_000, 1000]),
            // The same totals again add nothing.
            count("2026-11-09T08:00:06Z", [100_000, 40_000, 1000]),
            codex_line("event_msg", r#"{"type":"token_count","info":null}"#),
            codex_line(
                "response_item",
                r#"{"type":"message","content":"\"turn_context\""}"#,
            ),
            count("2026-11-09T08:02:00Z", [150_000, 90_000, 3000]),
        ],
    );
    let row = row(&home.session("codex/th-9"), "2026-11-09", "gpt-5.5");
    let tokens = Tokens {
        input: 60_000,
        cache_read: 90_000,
        output: 3000,
        ..Tokens::default()
    };
    assert_eq!((row.requests, row.tokens), (2, tokens));
    assert_near(
        (60_000.0 * 5.0 + 90_000.0 * 0.5 + 3000.0 * 30.0) / 1e6,
        row.usd,
    );
}

#[test]
fn totals_that_begin_again_count_whole() {
    let home = Home::new();
    home.codex(
        "2026/11/09",
        "rollout-x",
        &[
            codex_line("turn_context", r#"{"model":"gpt-5.5"}"#),
            count("2026-11-09T08:00:02Z", [100_000, 0, 0]),
            count("2026-11-09T08:00:03Z", [40_000, 0, 0]),
        ],
    );
    home.claude(
        "p/quiet",
        &[r#"{"type":"user","message":{"content":"hi"}}"#.into()],
    );
    let row = row(&home.session("codex/rollout-x"), "2026-11-09", "gpt-5.5");
    assert_eq!((row.requests, row.tokens.input), (2, 140_000));
    assert_eq!(
        sessions_named(&home),
        ["codex/rollout-x"],
        "no request is no session"
    );
}

fn sessions_named(home: &Home) -> Vec<String> {
    let sessions = super::super::session::sessions_of(&home.index());
    sessions
        .iter()
        .map(super::super::session::Session::key)
        .collect()
}

#[test]
fn the_gateways_logs_count_with_the_cost_they_give() {
    let home = Home::new();
    home.gateway("usage-20261101T000000-1", &[
        r#"{"time":"2026-11-08T10:00:00Z","model":"claude-haiku-5-5","tokens":{"input":1000,"output":20},"cost_usd":0.5}"#.into(),
    ]);
    home.gateway("usage", &[
        r#"{"time":"2026-11-09T10:00:00Z","model":"claude-opus-5-5","tokens":{"input":1000000},"cost_usd":null}"#.into(),
        r#"{"time":"2026-11-09T10:00:01Z","model":"","tokens":{}}"#.into(),
        r#"{"time":"2026-11-09T10:00:00Z","model":"claude-new","tokens":{"input":1,"cache_write_5m":2,"cache_write_1h":3,"cache_read":4,"output":5,"more":[]},"cost_usd":0.25}"#.into(),
        "not json".into(),
    ]);
    home.gateway(
        "token",
        &[r#"{"time":"2026-11-09T10:00:00Z","model":"claude-opus-5-5","cost_usd":9}"#.into()],
    );
    let session = home.session("gateway/gateway");
    let (usd, requests) = total(&session);
    assert_near(0.5 + 4.0 + 0.25, usd);
    assert_eq!(requests, 3);
    let new = row(&session, "2026-11-09", "claude-new");
    let tokens = Tokens {
        input: 1,
        cache_write_5m: 2,
        cache_write_1h: 3,
        cache_read: 4,
        output: 5,
    };
    assert_eq!((new.tokens, new.unpriced), (tokens, 0));
}

#[test]
fn only_what_was_added_is_read() {
    let home = Home::new();
    let path = home.claude("p/s2", &[opus("s2", "m1", "10:00:00", M, 0)]);
    home.index();
    // Half a line is not counted until it is whole.
    let line = opus("s2", "m2", "10:01:00", 0, M);
    append(&path, &line[..40]);
    assert_eq!(total(&home.session("claude/s2")).1, 1);
    append(&path, &format!("{}\n", &line[40..]));
    let (usd, requests) = total(&home.session("claude/s2"));
    assert_eq!(requests, 2);
    assert_near(24.0, usd);
}

#[test]
fn an_index_that_is_up_to_date_is_used_and_not_written() {
    let home = Home::new();
    let path = home.claude("p/s", &[opus("s", "m1", "10:00:00", M, 0)]);
    home.index();
    let index = home.places().index;
    let text = fs::read_to_string(&index)
        .unwrap()
        .replace("\"usd\":4", "\"usd\":99");
    fs::write(&index, &text).unwrap();
    set_written(&index, 5);
    assert_near(99.0, total(&home.session("claude/s")).0);
    assert_eq!(
        seconds_of(fs::metadata(&index).unwrap().modified().unwrap()),
        5
    );
    // The stamps an index holds are read when the file goes on.
    append(&path, &format!("{}\n", opus("s", "m2", "10:01:00", M, 0)));
    assert_eq!(home.index()[path.to_str().unwrap()].stamps.list().len(), 2);
    // Of another version, or damaged, it is made anew.
    for other in [
        text.replacen("\"version\":1", "\"version\":9", 1),
        "{nope".into(),
    ] {
        fs::write(&index, other).unwrap();
        assert_near(8.0, total(&home.session("claude/s")).0);
    }
}

#[test]
fn a_file_that_was_written_anew_is_read_again() {
    let home = Home::new();
    let lines = [
        opus("s3", "m1", "10:00:00", M, 0),
        opus("s3", "m2", "10:00:01", M, 0),
    ];
    home.claude("p/s3", &lines);
    home.index();
    home.claude("p/s3", &[opus("s3", "m9", "11:00:00", 0, M)]);
    assert_eq!(total(&home.session("claude/s3")), (20.0, 1));
}

#[test]
fn a_short_window_leaves_the_index_of_the_others_alone() {
    let home = Home::new();
    let line = answer("a", "m1", OPUS, "2026-11-01T10:00:00Z", [M, 0, 0, 0, 0]);
    let path = home.claude("p/a", &[line]);
    set_written(&path, NOW - 8 * 86_400);
    let old = home.claude(
        "p/old",
        &[answer(
            "old",
            "m1",
            OPUS,
            "2026-09-01T10:00:00Z",
            [M, 0, 0, 0, 0],
        )],
    );
    set_written(&old, NOW - 40 * 86_400);
    assert_eq!(home.index_of(60).len(), 2);
    assert_eq!(home.index_of(2).len(), 0, "neither was written in two days");
    let index = store::parse(&fs::read(home.places().index).unwrap()).unwrap();
    // The one a default report needs is kept; the older one is let go.
    assert_eq!(index.keys().collect::<Vec<_>>(), [path.to_str().unwrap()]);
    assert_eq!(home.index().len(), 1);
}

#[test]
fn what_is_no_file_of_an_agent_is_passed_over() {
    let home = Home::new();
    home.0.write(".claude/projects/p/notes.txt", "x");
    home.0.write(".claude/projects/p/folder.jsonl/x", "x");
    home.0.write(".codex/sessions/2026/11/9/x.jsonl", "x");
    home.0.write(".codex/sessions/2026/xx/09/x.jsonl", "x");
    home.0.write(".codex/sessions/2026/12/31/x.jsonl", "x");
    assert_eq!(home.index().len(), 0);
}

#[test]
fn a_file_that_cannot_be_opened_stops_nothing() {
    let home = Home::new();
    let found = Found {
        source: Source::Claude,
        path: home.0.at("none"),
        size: 9,
        written: 0,
    };
    let mut ledger = Ledger::new(Source::Claude);
    read_new(&found, &mut ledger, &mut Lines::new(), &Zone::default());
    assert_eq!(ledger, Ledger::new(Source::Claude));
}

#[test]
fn many_files_read_at_once_count_as_they_do_one_by_one() {
    let home = Home::new();
    let filler = format!(r#"{{"type":"user","message":"{}"}}"#, "x".repeat(700_000));
    for i in 0..12 {
        let id = format!("s{i}");
        let mut lines = vec![filler.clone(); 2];
        lines.insert(1, opus(&id, "m1", "10:00:00", M, 0));
        home.claude(&format!("p/{id}"), &lines);
    }
    let index = home.index();
    assert_eq!(index.len(), 12);
    assert!(
        index
            .values()
            .all(|ledger| ledger.rows.values().all(|row| (row.usd - 4.0).abs() < 1e-9))
    );
}

#[test]
fn a_run_adds_what_the_transcript_did_not_log() {
    let home = Home::new();
    home.claude(
        "p/s1",
        &[
            // Before the run began: not part of it.
            opus("s1", "m0", "09:59:59", M, 0),
            // At its very first second: part of it.
            opus("s1", "m1", "10:00:00", M, 0),
            run_state(r#""claude-opus-5-5":{"costUSD":10,"n":1},"claude-haiku-4-5":{"costUSD":1}"#),
        ],
    );
    let session = home.session("claude/s1");
    let (usd, requests) = total(&session);
    assert_near(4.0 + 10.0 + 1.0, usd);
    assert_eq!(requests, 2, "what was not logged is no request");
    assert_near(1.0, row(&session, "2026-11-09", "claude-haiku-4-5").usd);
}

#[test]
fn a_run_the_transcripts_cover_adds_nothing() {
    let home = Home::new();
    home.claude(
        "p/s1",
        &[
            opus("s1", "m1", "10:00:05", M, 0),
            opus("s1", "m1", "10:00:06", M, 0),
            run_state(r#""claude-opus-5-5":{"costUSD":2}"#),
            opus("s1", "m2", "10:01:00", M, 0),
            // A later state of the same run replaces the one before.
            run_state(r#""claude-opus-5-5":{"costUSD":9}"#),
        ],
    );
    // A subagent's requests are part of its session's run.
    home.claude(
        "p/s1/subagents/agent-1",
        &[opus("s1", "m3", "10:00:30", 250_000, 0)],
    );
    assert_near(9.0, total(&home.session("claude/s1")).0);
}

#[test]
fn a_run_state_that_is_damaged_adds_nothing() {
    let home = Home::new();
    home.claude("p/s1", &[
        opus("s1", "m1", "10:00:05", M, 0),
        r#"{"type":"cost-state","startTime":0,"modelUsage":{"claude-opus-5-5":{"costUSD":99}}}"#.into(),
        r#"{"type":"cost-state", broken"#.into(),
        r#"{"type":"cost-state","startTime":9000,"modelUsage":{"m":7}}"#.into(),
        r#"{"x":{"type":"cost-state"},"startTime":9000,"modelUsage":null}"#.into(),
        run_state(r#""claude-opus-5-5":null"#),
    ]);
    assert_near(4.0, total(&home.session("claude/s1")).0);
}

#[test]
fn a_null_is_the_same_as_nothing() {
    let home = Home::new();
    home.claude("p/n", &[
        r#"{"type":"assistant","message":{"model":"claude-opus-5-5","usage":{"input_tokens":1000000,"cache_creation":null,"output_tokens":null}}}"#.into(),
        r#"{"type":"assistant","message":{"model":"claude-opus-5-5","usage":null}}"#.into(),
        r#"{"type":"assistant","x":"usage","usage":1,"message":null}"#.into(),
        r#"{"type":"assistant","message":{"model":"claude-opus-5-5","usage":{"output_tokens":1.5}}}"#.into(),
    ]);
    assert_eq!(total(&home.session("claude/n")), (4.0, 1));
}

#[test]
fn much_to_read_is_shared_by_more_threads() {
    let few = |new| readers(new, 64);
    assert_eq!([few(0), few(SHARE - 1), few(SHARE)], [1, 1, 2]);
    assert_eq!([few(6 * SHARE), few(7 * SHARE), few(u64::MAX)], [7, 8, 8]);
    assert_eq!(readers(u64::MAX, 3), 3);
    let found = Found {
        source: Source::Codex,
        path: "/f".into(),
        size: 70,
        written: 0,
    };
    let mut known = Ledger::new(Source::Codex);
    known.offset = 40;
    let mut old = Ledgers::from([("/f".to_owned(), known)]);
    assert_eq!(Job::new(found, &mut old).len(), 30);
}

/// What the index on disk knows of a file.
fn stored(home: &Home, path: &Path) -> Ledger {
    let index = store::parse(&fs::read(home.places().index).unwrap()).unwrap();
    index[path.to_str().unwrap()].clone()
}

#[test]
fn what_was_read_is_kept_for_the_next_run() {
    let home = Home::new();
    let path = home.claude("p/s", &[opus("s", "m1", "10:00:00", M, 0)]);
    home.index();
    let before = stored(&home, &path).offset;
    append(&path, &format!("{}\n", opus("s", "m2", "10:01:00", M, 0)));
    home.index();
    assert_eq!(stored(&home, &path).offset, 2 * before);
    // A file that was emptied may grow beyond what was read of it before.
    fs::write(&path, "").unwrap();
    home.index();
    assert_eq!(stored(&home, &path).offset, 0);
}

#[test]
fn only_files_written_in_the_window_are_looked_at() {
    let home = Home::new();
    for (name, day) in [("a", 1), ("b", 3)] {
        let path = home.claude(&format!("p/{name}"), &[opus(name, "m", "10:00:00", M, 0)]);
        set_written(&path, NOW - day * 86_400);
    }
    assert_eq!([home.index_of(2).len(), home.index_of(3).len()], [1, 2]);
}

#[test]
fn a_file_read_in_pieces_counts_as_it_does_whole() {
    let line = opus("s", "m1", "10:00:00", M, 0);
    let text = format!("{line}\n{}\n", opus("s", "m2", "10:01:00", M, 0));
    let whole = count_lines(0, text.as_bytes(), &[text.len()]);
    assert!(whole.contains("\"requests\":2"), "{whole}");
    let pieces = [line.len(), line.len() + 9, text.len()];
    assert_eq!(count_lines(0, text.as_bytes(), &pieces), whole);
}

#[test]
fn a_rollout_begun_two_days_before_the_window_is_read() {
    let home = Home::new();
    for day in ["04", "05", "10", "11"] {
        let turn = codex_line("turn_context", r#"{"model":"gpt-5.5"}"#);
        let lines = [turn, count("2026-11-09T08:00:00Z", [9, 0, 0])];
        home.codex(&format!("2026/11/{day}"), day, &lines);
    }
    let read: Vec<String> = home
        .index_of(2)
        .into_values()
        .map(|ledger| ledger.session)
        .collect();
    assert_eq!(read, ["05", "10"]);
}
