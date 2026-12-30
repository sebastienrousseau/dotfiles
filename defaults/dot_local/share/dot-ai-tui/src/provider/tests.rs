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
        assert_eq!(command, [agent, word]);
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
