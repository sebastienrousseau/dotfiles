// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A window of any size: a whole screen, a half, a third or a quarter of one,
//! beside or above another.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::{AGENT, Stage, click, command, press, send, text, wait};
use crate::decide::{LEAST_COLUMNS, LEAST_ROWS};
use crate::threads::Item;
use petitcarnets::testing::TestProgram;

/// Columns and rows of the tiles of a laptop's and a large screen.
pub(super) fn tiles() -> Vec<(u16, u16)> {
    let mut tiles = vec![(LEAST_COLUMNS, LEAST_ROWS)]
        .into_iter()
        .map(|(c, r)| (u16::try_from(c).unwrap(), u16::try_from(r).unwrap()))
        .collect::<Vec<_>>();
    for (columns, rows) in [(160, 45), (213, 56), (284, 75)] {
        for across in 1..=4 {
            for down in 1..=4 {
                tiles.push((columns / across, (rows / down).max(10)));
            }
        }
    }
    tiles
}

pub(super) fn box_is_whole(test: &TestProgram<Screen>, at: &str) {
    let picture = text(test);
    for part in ["╭", "╮", "╰", "╯"] {
        assert!(picture.contains(part), "{at}: no {part} in:\n{picture}");
    }
    assert!(test.screen().cursor_visible(), "{at}: no cursor");
}

#[test]
fn a_question_can_be_answered_in_every_tile() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(160, 45);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    for (columns, rows) in tiles() {
        test.resize(columns, rows);
        let (at, picture) = (format!("{columns}x{rows}"), text(&test));
        for part in ["Approval needed", "[y ", "[a ", "[n Decline]"] {
            assert!(picture.contains(part), "{at}: no {part:?} in:\n{picture}");
        }
        let seen = picture.contains("make install") || picture.contains("v shows");
        assert!(seen, "{at}:\n{picture}");
        box_is_whole(&test, &at);
    }
    let (columns, rows) = tiles()[0];
    test.resize(columns, rows);
    click(&mut test, "[n Decline]");
    test.resize(100, 30);
    wait(&mut test, "I leave it.");
}

#[test]
fn a_long_question_says_that_there_is_more_of_it() {
    let long = AGENT.replace("make install", &"one more word ".repeat(120));
    let stage = Stage::new(&long);
    let mut test = stage.open(160, 45);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    for (columns, rows) in tiles() {
        test.resize(columns, rows);
        let (at, picture) = (format!("{columns}x{rows}"), text(&test));
        assert!(picture.contains("[n Decline]"), "{at}:\n{picture}");
        let whole = picture.matches("one").count() >= 120;
        assert!(whole || picture.contains("v shows"), "{at}:\n{picture}");
        box_is_whole(&test, &at);
    }
}

#[test]
fn the_chosen_entry_is_in_sight_in_every_tile() {
    let stage = Stage::new("");
    let mut test = stage.open(160, 45);
    test.type_text("/");
    for _ in 0..9 {
        press(&mut test, "down");
    }
    for (columns, rows) in tiles() {
        test.resize(columns, rows);
        let picture = text(&test);
        assert!(picture.contains("› "), "{columns}x{rows}:\n{picture}");
        box_is_whole(&test, &format!("{columns}x{rows}"));
    }
}

#[test]
fn the_chosen_thread_is_in_sight_in_every_tile() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for i in 0..30 {
        let title = format!("Thread {i:02}");
        let mut head = Stage::head(&format!("t{i:02}"), &title, 60 * (i + 1));
        head.pinned = i < 4;
        store.save(&head).unwrap();
    }
    let mut test = stage.open(160, 45);
    press(&mut test, "tab");
    for row in [0, 7, 29] {
        while test.model().row < row {
            press(&mut test, "down");
        }
        for (columns, rows) in tiles() {
            test.resize(columns, rows);
            let (picture, title) = (text(&test), format!("Thread {row:02}"));
            assert!(
                picture.contains(&title),
                "{columns}x{rows}: no {title}:\n{picture}"
            );
        }
    }
}

#[test]
fn the_box_never_takes_the_whole_window() {
    let stage = Stage::new("");
    let store = stage.world().store;
    store.save(&Stage::head("a", "Talk", 60)).unwrap();
    store
        .append(
            "a",
            &[Item::User("x".into()), Item::Agent("the last word".into())],
        )
        .unwrap();
    let mut test = stage.open(160, 45);
    click(&mut test, "Talk");
    test.bytes(format!("\x1b[200~{}\x1b[201~", "many words ".repeat(90)));
    for (columns, rows) in tiles() {
        test.resize(columns, rows);
        let picture = text(&test);
        assert!(
            picture.contains("the last word"),
            "{columns}x{rows}:\n{picture}"
        );
        box_is_whole(&test, &format!("{columns}x{rows}"));
    }
}

#[test]
fn a_narrow_window_says_what_other_threads_want() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(53, 24);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    command(&mut test, "clear");
    assert!(text(&test).contains("1 waiting"), "{}", text(&test));
    click(&mut test, "1 waiting");
    assert!(text(&test).contains("Approval"));
    press(&mut test, "enter");
    assert!(text(&test).contains("Approval needed"));
}

#[test]
fn a_window_with_no_room_says_so_and_comes_back() {
    let stage = Stage::new("");
    let mut test = stage.open(100, 30);
    test.type_text("kept words");
    test.resize(20, 5);
    assert!(text(&test).contains("Make the window"));
    assert!(text(&test).contains("ctrl+c quits"), "and how to leave");
    test.resize(20, 1);
    assert!(
        !text(&test).contains("ctrl+c"),
        "one row has room for one line"
    );
    test.resize(100, 30);
    assert!(text(&test).contains("kept words"));
}
