// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;

#[test]
fn an_unknown_access_word_is_the_careful_one() {
    for a in Access::ALL {
        assert_eq!(Access::from_word(a.word()), a);
        assert_ne!(a.label(), "");
    }
    assert_eq!(Access::from_word("root"), Access::Supervised);
}

#[test]
fn each_choice_has_the_number_it_is_decided_by() {
    let access = [
        Access::Supervised,
        Access::Edits,
        Access::Auto,
        Access::Full,
    ];
    assert_eq!(access.map(|a| a as u8), [0, 1, 2, 3]);
    assert_eq!(access, Access::ALL);
    let kinds = [Kind::Read, Kind::Edit, Kind::Run, Kind::Fetch, Kind::Other];
    assert_eq!(kinds.map(|k| k as u8), [0, 1, 2, 3, 4]);
    let answers = [0, 1, 2, 3, 4].map(Answer::from_number);
    assert_eq!(
        answers,
        [
            None,
            Some(Answer::Once),
            Some(Answer::Session),
            Some(Answer::Decline),
            None
        ]
    );
    for access in Access::ALL {
        let kept = Access::from_disk(access.word());
        assert_eq!(kept == access, access != Access::Full);
    }
}

#[test]
fn every_agent_has_a_wire_that_starts_it_by_name() {
    for agent in [
        "claude",
        "codex",
        "goose",
        "copilot",
        "aider",
        "one-not-known",
    ] {
        assert_eq!(wire(agent, Setup::default()).command()[0], agent);
    }
    for (agent, word) in [
        ("goose", "acp"),
        ("kimi", "acp"),
        ("agy", "acp"),
        ("opencode", "acp"),
        ("copilot", "--acp"),
        ("qwen", "--acp"),
    ] {
        let command = wire(agent, Setup::default()).command();
        assert_eq!(command[..2], [agent, word]);
        assert_eq!(command[2..], *asks::words(agent, Access::Supervised));
    }
    assert_eq!(accesses("claude").len(), 4);
    assert!(!accesses("kimi").contains(&Access::Auto));
    assert_eq!(accesses("aider"), &[]);
}

#[test]
fn an_agent_without_a_protocol_only_prints_its_answer() {
    let mut aider = wire("aider", Setup::default());
    let said = |text: &str| Reply {
        events: vec![Event::Text(text.to_owned())],
        lines: Vec::new(),
    };
    assert_eq!(aider.read("{}"), said("{}\n"));
    // What it says of itself is no part of the answer.
    let mut aider = wire("aider", Setup::default());
    for line in [
        "Aider v0.86.2",
        "Model: m with diff",
        "",
        "────\r",
        "Git repo: none",
    ] {
        assert_eq!(aider.read(line), Reply::default(), "{line}");
    }
    assert_eq!(aider.read("ready"), said("ready\n"));
    assert_eq!(aider.read("Model: T"), said("Model: T\n"));
    assert_eq!(
        aider.read("Tokens: 2.3k sent, 1 received."),
        Reply::default()
    );
    assert_eq!(
        wire("amp", Setup::default()).read("Model: T"),
        said("Model: T\n")
    );
    // Nothing is written to it: it reads its message from its words.
    for reply in [
        aider.greet(),
        aider.prompt("hi"),
        aider.answer("q", Answer::Once),
        aider.stop(),
    ] {
        assert_eq!(reply, Reply::default());
    }
    assert!(!aider.steers());
}

#[test]
fn a_question_says_its_title_once() {
    let text = |title: &str, detail: &str| {
        let (id, kind) = (String::new(), Kind::Other);
        let (title, detail) = (title.to_owned(), detail.to_owned());
        let lasting = false;
        Question {
            id,
            kind,
            title,
            detail,
            lasting,
        }
        .text()
    };
    assert_eq!(text("ls", "command: ls"), "command: ls");
    assert_eq!(text("a…", "command: a\nb"), "command: a\nb");
    assert_eq!(text("pay", "amount: 5"), "pay\namount: 5");
    assert_eq!(text("pay", ""), "pay");
}

#[test]
fn a_long_title_is_cut_to_one_line() {
    assert_eq!(first_line("\n  ls -la  \n", 20), "ls -la");
    assert_eq!(first_line("a\nb", 20), "a…");
    assert_eq!(first_line("abcdef", 3), "abc…");
    assert_eq!(first_line("abc", 3), "abc");
    assert_eq!(first_line("", 3), "");
}

#[test]
fn codex_costs_what_its_tokens_cost() {
    // The totals of three short turns of Codex 0.175.0, and one that writes
    // to the cache.
    let mut wire = super::wire("codex", Setup::default());
    wire.greet();
    let begun = r#"{"id":3,"result":{"thread":{"id":"t"},"model":"gpt-6.1-terra"}}"#;
    let mut spent = 0;
    let calls = [
        (14_106, 12_032, 0, 5, 14_106, 12_032, 0, 5),
        (28_237, 26_135, 0, 33, 14_131, 14_103, 0, 28),
        (42_491, 40_263, 0, 38, 14_254, 14_128, 0, 5),
        (56_762, 54_444, 0, 43, 14_271, 14_181, 0, 5),
        (66_762, 54_444, 10_000, 43, 10_000, 0, 10_000, 0),
    ];
    let usage = |i, c, w, o| {
        format!(
            r#"{{"inputTokens":{i},"cachedInputTokens":{c},"cacheWriteInputTokens":{w},"outputTokens":{o}}}"#
        )
    };
    let turn = r#"{"method":"turn/started","params":{"threadId":"t","turn":{"id":"u"}}}"#;
    let mut lines = vec![begun.to_owned(), turn.to_owned()];
    for (a, b, c, d, e, f, g, h) in calls {
        let (total, last) = (usage(a, b, c, d), usage(e, f, g, h));
        lines.push(format!(
            r#"{{"method":"thread/tokenUsage/updated","params":{{"threadId":"t","tokenUsage":{{"total":{total},"last":{last}}}}}}}"#
        ));
    }
    for line in lines {
        for event in wire.read(&line).events {
            if let Event::Spent(more) = event {
                spent += more.expect("the price is known");
            }
        }
    }
    // 2,318 of input at $1, 54,444 read at $0.05, 43 of output at $5 and
    // 10,000 written at $1.25; each call is rounded up.
    assert!(spent.abs_diff(17_755) <= 5, "{spent}");
}

#[test]
fn the_faster_service_of_codex_costs_double_from_when_it_is_chosen() {
    let mut wire = super::wire("codex", Setup::default());
    let usage = |total: u64| {
        let of = |n: u64| format!(r#"{{"inputTokens":{n},"outputTokens":0}}"#);
        let (total, last) = (of(total), of(1000));
        format!(
            r#"{{"method":"thread/tokenUsage/updated","params":{{"threadId":"t","tokenUsage":{{"total":{total},"last":{last}}}}}}}"#
        )
    };
    let chosen = |thread: &str| {
        format!(
            r#"{{"method":"thread/settings/updated","params":{{"threadId":"{thread}","threadSettings":{{"serviceTier":"priority"}}}}}}"#
        )
    };
    let mut spent = Vec::new();
    for line in [
        r#"{"id":3,"result":{"thread":{"id":"t"},"model":"gpt-6.1-terra"}}"#.to_owned(),
        r#"{"method":"turn/started","params":{"threadId":"t","turn":{"id":"u"}}}"#.to_owned(),
        usage(1000),
        chosen("helper"),
        usage(2000),
        chosen("t"),
        usage(3000),
    ] {
        spent.extend(wire.read(&line).events.into_iter().filter_map(|e| match e {
            Event::Spent(more) => more,
            _ => None,
        }));
    }
    assert_eq!(spent, [1000, 1000, 2000]);
}
