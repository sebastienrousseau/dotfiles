// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What each line adds to the ledger of its file.

use super::super::testing::{answer, codex_line, count};
use super::*;
use crate::zone::tests::zone_of;

const TIME: &str = "2026-11-09T10:00:00Z";

/// A ledger of `source` that has read `lines`.
fn ledger(source: Source, lines: &[String]) -> Ledger {
    let mut ledger = Ledger::new(source);
    let zone = Zone::default();
    let context = Context {
        zone: &zone,
        written: 0,
        name: "file",
    };
    for line in lines {
        ledger.read_line(line.as_bytes(), &context);
    }
    ledger
}

#[test]
fn a_time_is_on_the_day_of_the_place() {
    let day = |zone: &str| {
        let context = Context {
            zone: &zone_of(zone),
            written: 23 * 3600,
            name: "",
        };
        [context.day(None), context.day(Some(3600))]
    };
    assert_eq!(day("XXX-2"), ["1970-01-02", "1970-01-01"]);
    assert_eq!(day("XXX2"), ["1970-01-01", "1969-12-31"]);
}

#[test]
fn only_lines_with_a_mark_are_read() {
    let lines = b"{\"usage\":1}\n{\"token_count\":1}\n{\"none\":1}\n";
    let read = |source: Source| {
        let mut read = 0;
        crate::lines::each_line(lines, source.marks(), |_| read += 1);
        read
    };
    let sources = [Source::Claude, Source::Codex, Source::Gateway];
    assert_eq!(sources.map(read), [1, 1, 3]);
}

#[test]
fn a_message_told_again_has_one_stamp() {
    let (opus, haiku) = ("claude-opus-5-5", "claude-haiku-5-5");
    let line = |id: &str, model: &str| answer("s", id, model, TIME, [1, 0, 0, 0, 1]);
    let read = ledger(
        Source::Claude,
        &[
            line("a", opus),
            line("a", opus),
            line("b", haiku),
            line("", haiku),
            line("", haiku),
        ],
    );
    let stamps = read.stamps.list();
    let models: Vec<&str> = stamps.iter().map(|s| &*s.model).collect();
    assert_eq!(models, [opus, haiku, haiku, haiku]);
    assert!(Arc::ptr_eq(&stamps[1].model, &stamps[2].model));
    assert!(read.stamps.as_stored().is_none());
    let array = r#"[{"t":1,"m":"a","usd":2}]"#;
    let stored = Stamps::stored(array.as_bytes());
    assert_eq!((stored.as_stored(), stored.list().len()), (Some(array), 1));
}

#[test]
fn only_a_whole_line_of_the_assistant_is_a_request() {
    let line = answer("s", "a", "claude-opus-5-5", TIME, [1, 0, 0, 0, 1]);
    let read = |line: &str| ledger(Source::Claude, &[line.to_owned()]).rows.len();
    let person = line.replace(r#""type":"assistant""#, r#""type":"user""#);
    let parts = [line.as_str(), &person, &line[..line.len() - 1]];
    assert_eq!(parts.map(read), [1, 0, 0]);
}

#[test]
fn an_empty_name_of_a_session_or_model_is_none() {
    let read = ledger(
        Source::Codex,
        &[
            codex_line("session_meta", r#"{"id":"th"}"#),
            codex_line("session_meta", r#"{"id":""}"#),
            codex_line("turn_context", r#"{"model":"gpt-5.5"}"#),
            codex_line("turn_context", r#"{"model":""}"#),
        ],
    );
    assert_eq!((&*read.session, &*read.model), ("th", "gpt-5.5"));
}

/// What Codex wrote to the cache has a price of its own.
#[test]
fn input_that_codex_wrote_to_the_cache_is_counted_as_that() {
    let cached = r#""cached_input_tokens":30"#;
    let line = count(TIME, [100, 30, 5]);
    let line = line.replace(
        cached,
        &format!(r#"{cached},"cache_write_input_tokens":20"#),
    );
    let read = ledger(Source::Codex, &[line]);
    let rows: Vec<Tokens> = read.rows.values().map(|row| row.tokens).collect();
    let wanted = Tokens {
        input: 50,
        cache_write_5m: 20,
        cache_read: 30,
        output: 5,
        ..Tokens::default()
    };
    assert_eq!(rows, [wanted]);
}

#[test]
fn totals_of_which_any_shrank_began_again() {
    for less in [[50, 0, 100], [100, 0, 50], [100, 5, 100]] {
        let first = [100, 10, 100];
        let read = ledger(Source::Codex, &[count(TIME, first), count(TIME, less)]);
        let output: i64 = read.rows.values().map(|row| row.tokens.output).sum();
        assert_eq!(output, 100 + less[2], "{less:?}");
    }
}

#[test]
fn a_run_state_that_is_none_is_not_read() {
    let good = r#"{"type":"cost-state","startTime":9000,"modelUsage":{"m":{"costUSD":2}}}"#;
    let begun = |line: &str| RunLine::parse(line.as_bytes()).map(|run| run.start);
    assert_eq!(begun(good), Some(9));
    for other in [
        good.replace("9000", "0"),
        good.replace("cost-state", "user"),
        good[..good.len() - 1].to_owned(),
    ] {
        assert_eq!(begun(&other), None, "{other}");
    }
}

#[test]
fn only_a_count_of_tokens_gives_totals() {
    let line = count(TIME, [1, 0, 1]);
    let other = line.replace(r#""type":"token_count""#, r#""type":"other""#);
    assert!(CodexLine::parse(line.as_bytes()).is_some());
    assert_eq!(CodexLine::parse(other.as_bytes()), None);
}

#[test]
fn what_is_cached_is_split_by_how_long() {
    let line = answer("s", "a", "claude-opus-5-5", TIME, [0, 100, 200, 0, 0]);
    let read = ledger(Source::Claude, &[line]);
    let tokens = read.rows.values().next().unwrap().tokens;
    assert_eq!((tokens.cache_write_5m, tokens.cache_write_1h), (100, 200));
}
