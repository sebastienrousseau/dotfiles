// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Reading what is there: pages, folds, the wheel, and going from one thread
//! to the next.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::{AGENT, Stage, click, press, send, settle, text, wait};
use crate::changes::File;
use crate::provider::{Kind, Progress, Tool};
use crate::threads::Item;
use petitcarnets::testing::TestProgram;

/// One turn of the wheel at the 60th column and 10th row.
const WHEEL_UP: &str = "\x1b[<64;60;10M";
const WHEEL_DOWN: &str = "\x1b[<65;60;10M";

fn tool(kind: Kind, title: &str, output: &str) -> Item {
    Item::Tool(Tool {
        id: title.into(),
        kind,
        title: title.into(),
        output: output.into(),
        progress: Progress::Done,
    })
}

#[test]
fn a_page_is_turned_with_the_keys_and_the_wheel() {
    // Each member of the input is a line of the page.
    let more: Vec<String> = (0..200)
        .map(|n| format!(r#","k{n}":"step {n:03}.""#))
        .collect();
    let long = format!(r#""make install"{}"#, more.concat());
    let stage = Stage::new(&AGENT.replace(r#""make install""#, &long));
    let mut test = stage.open(120, 30);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    settle(&mut test);
    test.type_text("v");
    let shows = |test: &TestProgram<Screen>, first: &str, key: &str| {
        let picture = text(test);
        assert!(picture.contains(first), "{key}: no {first:?}:\n{picture}");
    };
    shows(&test, "command: make install", "v");
    for (key, line) in [("end", "step 199."), ("home", "make install")] {
        press(&mut test, key);
        shows(&test, line, key);
    }
    press(&mut test, "pgdown");
    assert!(!text(&test).contains("command: make"), "a page further");
    press(&mut test, "pgup");
    press(&mut test, "down");
    press(&mut test, "down");
    press(&mut test, "down");
    assert!(
        !text(&test).contains("command: make"),
        "three lines further"
    );
    test.bytes(WHEEL_UP);
    shows(&test, "command: make", "the wheel");
    test.bytes(WHEEL_DOWN);
    assert!(!text(&test).contains("command: make"));
    press(&mut test, "esc");
    shows(&test, "[n Decline]", "esc");
}

#[test]
fn the_work_of_a_turn_is_unfolded_with_a_key_or_a_click() {
    let stage = Stage::new("");
    let store = stage.world().store;
    store.save(&Stage::head("a", "Talk", 60)).unwrap();
    let file = |n: u64| File {
        path: format!("src/part{n:02}.rs"),
        added: n,
        removed: 0,
    };
    let items = [
        Item::User("Fix it".into()),
        Item::Thought("First the tests".into()),
        tool(Kind::Fetch, "example.org", ""),
        tool(Kind::Run, "make", "all is built"),
        Item::Agent("It is fixed.".into()),
        Item::Worked(75),
        Item::Changes("x".into(), "y".into(), (0..60).map(file).collect()),
    ];
    store.append("a", &items).unwrap();
    let mut test = stage.open(120, 100);
    click(&mut test, "Talk");
    assert!(!text(&test).contains("First the tests"));
    press(&mut test, "ctrl+o");
    for part in ["First the tests", "Fetch example.org", "✓ Run make", "more"] {
        assert!(text(&test).contains(part), "{part}:\n{}", text(&test));
    }
    click(&mut test, "Run make");
    assert!(text(&test).contains("all is built"));
    click(&mut test, "Worked for 1m 15s");
    assert!(!text(&test).contains("First the tests"));
}

#[test]
fn the_thread_above_or_below_is_a_key_away() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for (id, ago) in [("a", 60), ("b", 120), ("c", 180)] {
        store
            .save(&Stage::head(id, &format!("Talk {id}"), ago))
            .unwrap();
    }
    let mut test = stage.open(120, 30);
    for (key, title) in [
        ("alt+down", "Talk a"),
        ("alt+down", "Talk b"),
        ("alt+down", "Talk c"),
        ("alt+down", "Talk c"),
        ("alt+up", "Talk b"),
    ] {
        press(&mut test, key);
        let picture = text(&test);
        assert!(
            picture.contains(&format!("harbor / {title}")),
            "{key}:\n{picture}"
        );
    }
}

/// Whether the bell rang: the one that ends a window title is none.
fn rang(test: &TestProgram<Screen>) -> bool {
    let output = String::from_utf8_lossy(test.output());
    let mut parts = output.split("\x1b]");
    let begin = parts.next().unwrap_or_default();
    let after = |part: &str| part.split_once('\x07').map(|p| p.1.contains('\x07'));
    begin.contains('\x07') || parts.any(|p| after(p).unwrap_or(false))
}

#[test]
fn a_person_who_looks_elsewhere_hears_a_bell() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 30);
    send(&mut test, "go");
    wait(&mut test, "Done now.");
    assert!(!rang(&test), "they were here");
    test.bytes("\x1b[O");
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    assert!(rang(&test));
    test.bytes("\x1b[I");
    settle(&mut test);
    test.type_text("y");
    wait(&mut test, "It ran.");
}

#[test]
fn a_terminal_that_is_light_gets_the_light_colours() {
    let stage = Stage::new("");
    let mut world = stage.world();
    world.plain = false;
    let mut test = TestProgram::new(Screen::new(world, ""), 120, 30);
    let dark = test.model().theme;
    test.bytes("\x1b]11;rgb:ffff/ffff/ffff\x1b\\");
    assert_eq!(test.model().theme, Theme::new(false, ""));
    assert_ne!(test.model().theme, dark);
    test.bytes("\x1b]11;rgb:0000/0000/0000\x1b\\");
    assert_eq!(test.model().theme, dark);
}
