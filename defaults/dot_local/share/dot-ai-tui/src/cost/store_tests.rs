// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The index is what the Go program writes, and is read back as it was.

use super::super::testing::{Home, answer, append, run_state};
use super::*;

/// What the Go program wrote for these lines, with half a line at the end.
const GO: &str = include_str!("../../tests/data/cost/go-index.json");

/// The file that index is about, whose path stands in it as `HOME`.
fn home_of_go() -> (Home, String) {
    let home = Home::new();
    let opus = |id, time, input| answer("s1", id, "claude-opus-5-5", time, [input, 0, 0, 0, 7]);
    let path = home.claude(
        "p/s1",
        &[
            opus("m1", "2026-11-09T10:00:05Z", 1_000_000),
            opus("m2", "2026-11-09T10:00:06.5Z", 3),
            run_state(r#""claude-opus-5-5":{"costUSD":9.25},"claude-<b>":{"costUSD":1e-7}"#),
        ],
    );
    append(&path, "{\"type\":\"assi");
    let index = GO.trim_end().replace("HOME", path.to_str().unwrap());
    (home, index)
}

#[test]
fn an_index_is_byte_for_byte_what_go_writes() {
    let (home, go) = home_of_go();
    // Only the unfinished line is kept another way: it is read again.
    let ours = go.replace(r#""partial":"{\"type\":\"assi""#, r#""partial":"""#);
    let offset = |text: &str| {
        parse(text.as_bytes())
            .unwrap()
            .values()
            .next()
            .unwrap()
            .offset
    };
    let ours = ours.replace(
        &format!("\"offset\":{}", offset(&go) + 13),
        &format!("\"offset\":{}", offset(&go)),
    );
    assert_eq!(text_of(&home.index()).unwrap(), ours);
    assert_eq!(fs::read_to_string(home.places().index).unwrap(), ours);
}

#[test]
fn an_index_of_go_is_gone_on_from() {
    let (home, go) = home_of_go();
    let ledgers = parse(go.as_bytes()).unwrap();
    assert_eq!(ledgers.values().map(|l| l.rows.len()).sum::<usize>(), 1);
    // The totals are changed, to see that they are taken from there.
    home.0.write(
        ".cache/dot/ai/cost-index.json",
        go.replace("\"requests\":2", "\"requests\":40"),
    );
    let path = home.0.at(".claude/projects/p/s1.jsonl");
    let rest = answer(
        "s1",
        "m3",
        "claude-opus-5-5",
        "2026-11-09T11:00:00Z",
        [0, 0, 0, 0, 1],
    );
    append(&path, &format!("{}\n", &rest[13..]));
    let index = home.index();
    let ledger = index.values().next().unwrap();
    assert_eq!(ledger.rows["2026-11-09|claude-opus-5-5"].requests, 41);
    assert_eq!(ledger.stamps.list().len(), 3);
}

#[test]
fn what_is_written_is_read_back_as_it_was() {
    let (home, _) = home_of_go();
    let index = home.index();
    let text = text_of(&index).unwrap();
    let back = parse(text.as_bytes()).unwrap();
    assert_eq!(text_of(&back).unwrap(), text);
    let (was, is) = (
        index.values().next().unwrap(),
        back.values().next().unwrap(),
    );
    assert_eq!(
        (&was.rows, &was.run, &was.last),
        (&is.rows, &is.run, &is.last)
    );
    assert_eq!(was.stamps.list(), is.stamps.list());
}

#[test]
fn a_file_the_index_cannot_vouch_for_is_read_anew() {
    let file = |agent: &str, offset: i64, partial: &str| {
        let text = format!(
            r#"{{"version":1,"more":[],"files":{{"/f":{{"agent":"{agent}","size":-1,"offset":{offset},"partial":"{partial}","more":1}}}}}}"#
        );
        parse(text.as_bytes())
            .unwrap()
            .get("/f")
            .map(|ledger| ledger.offset)
    };
    assert_eq!(file("claude", 10, "abc"), Some(7));
    assert_eq!(file("claude", 2, "abc"), None, "more was kept than read");
    assert_eq!(file("claude", 10, "a\u{FFFD}"), None, "bytes were lost");
    assert_eq!(file("claude", -1, ""), None);
    assert_eq!(file("other", 10, ""), None);
}

#[test]
fn a_damaged_index_is_no_index() {
    let (_, go) = home_of_go();
    for len in 0..go.len() {
        assert_eq!(parse(&go.as_bytes()[..len]), None, "{len}");
    }
    for text in [
        "{}",
        "[]",
        "null",
        r#"{"version":1,"files":[]}"#,
        r#"{"version":1,"files":{"a":1}}"#,
    ] {
        assert_eq!(parse(text.as_bytes()), None, "{text}");
    }
    assert_eq!(
        parse(br#"{"version":1,"files":null}"#),
        Some(Ledgers::new())
    );
    let null = go.replace("\"state\":{", "\"state\":null,\"was\":{");
    assert_eq!(
        parse(null.as_bytes()).unwrap().values().next().unwrap().run,
        None
    );
}

#[test]
fn an_index_is_saved_whole_and_for_its_owner_alone() {
    use std::os::unix::fs::PermissionsExt;
    let (home, _) = home_of_go();
    let index = home.index();
    let path = home.places().index;
    let mode = |path: &Path| fs::metadata(path).unwrap().permissions().mode() & 0o777;
    assert_eq!((mode(&path), mode(path.parent().unwrap())), (0o600, 0o700));
    assert_eq!(
        fs::read_dir(path.parent().unwrap()).unwrap().count(),
        1,
        "no draft stays"
    );
    // Below a file there can be no folder.
    assert!(save(&path.join("x/y.json"), &index).is_err());
    // A folder in its place cannot be replaced; the draft goes.
    let taken = home.0.at("taken");
    fs::create_dir_all(taken.join("full")).unwrap();
    assert!(save(&taken, &index).is_err());
    assert_eq!(fs::read_dir(home.0.at("")).unwrap().count(), 3);
}

#[test]
fn a_cost_json_cannot_hold_is_not_saved() {
    let (home, _) = home_of_go();
    let mut index = home.index();
    index.values_mut().next().unwrap().last.usd = f64::INFINITY;
    let path = home.0.at("other.json");
    assert!(save(&path, &index).is_err());
    assert!(!path.exists());
}

#[test]
fn a_request_told_again_counts_once_also_after_a_damaged_index() {
    let (home, go) = home_of_go();
    let path = home.0.at(".claude/projects/p/s1.jsonl");
    let again = answer(
        "s1",
        "m2",
        "claude-opus-5-5",
        "2026-11-09T10:00:07Z",
        [3, 0, 0, 0, 9],
    );
    append(&path, &format!("\n{again}\n"));
    let of = |index: &str| {
        home.0.write(".cache/dot/ai/cost-index.json", index);
        let index = home.index();
        let rows = &index.values().next().unwrap().rows;
        rows.values().map(|r| r.requests).collect::<Vec<_>>()
    };
    assert_eq!(of(&go), [2]);
    // The row that held it is under another name: there is nothing to undo.
    let key = r#""2026-11-09|claude-opus-5-5":{"#;
    let other = go.replace(key, r#""2026-11-09|another":{"#);
    assert_eq!(of(&other), [2, 1]);
}

#[test]
fn stamps_end_at_the_first_that_is_damaged() {
    let (_, go) = home_of_go();
    let damaged = go.replace(r#"{"t":1794218406,"#, r#"{"t":"late","#);
    let index = parse(damaged.as_bytes()).unwrap();
    let ledger = index.values().next().unwrap();
    assert_eq!(ledger.stamps.list().len(), 1);
}

#[test]
fn an_index_needs_a_place() {
    assert!(save(Path::new(""), &Ledgers::new()).is_err());
}

#[test]
fn an_index_of_codex_is_read_back_as_it_was() {
    let mut ledger = Ledger::new(Source::Codex);
    ledger.model = "gpt-5.5".into();
    ledger.totals.input = 7;
    ledger.last.unpriced = 9;
    let index = Ledgers::from([("/f".to_owned(), ledger)]);
    let text = text_of(&index).unwrap();
    assert_eq!(parse(text.as_bytes()), Some(index));
    assert_eq!(rewrite_index(text.as_bytes()), Some(text));
    assert_eq!(rewrite_index(b"{"), None);
}
