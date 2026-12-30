// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Leaving the screen, and coming back to it from another window.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::*;
use crate::stay::Ask;
use petitcarnets::testing::TestProgram;
use std::fs;

/// A screen that stays in a tmux, which writes down what it is told.
fn staying(stage: &Stage) -> TestProgram<Screen> {
    let tmux = stage.folder.path.join("dot");
    let mut world = stage.world();
    world.stays_in = Some(tmux.to_string_lossy().into_owned());
    let screen = Screen::new(world, "");
    let link = screen.link();
    let test = TestProgram::new(screen, 120, 40);
    Screen::wake_with(&link, test.sender());
    test
}

#[test]
fn agents_go_on_when_the_window_is_left() {
    let leave = r#"[ "$1" = detach-client ] && { echo left > "$0.left"; exit; }"#;
    let stage = Stage::new(&format!("{leave}\n{AGENT}"));
    let mut test = staying(&stage);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    press(&mut test, "tab");
    press(&mut test, "ctrl+d");
    let left = stage.folder.path.join("dot.left");
    for _ in 0..4000 {
        if left.exists() {
            break;
        }
        std::thread::sleep(Duration::from_millis(5));
    }
    assert!(left.exists(), "the window is closed");
    assert!(!test.is_finished() && test.model().talk().is_busy());
}

#[test]
fn the_screen_ends_when_nobody_works() {
    let mut test = staying(&Stage::new(""));
    press(&mut test, "ctrl+d");
    assert!(test.is_finished());
}

#[test]
fn who_comes_back_sees_what_they_asked_for() {
    let stage = Stage::new("");
    let store = stage.world().store;
    let harbor = stage.world().folder;
    let other = stage.folder.path.join("other");
    fs::create_dir(&other).unwrap();
    for (id, title, folder, ago) in [
        ("a", "Old here", &harbor, 60),
        ("b", "New here", &harbor, 30),
        ("c", "There", &other, 1),
    ] {
        let mut head = Stage::head(id, title, ago);
        head.folder = folder.to_string_lossy().into_owned();
        store.save(&head).unwrap();
    }
    let mut test = stage.open(120, 40);
    let ear = test.model().ear();
    let mut ask = |ask, folder: &std::path::Path| {
        ear(ask, folder.to_owned());
        test.advance(Duration::from_millis(5));
        let screen = test.model();
        let head = &screen.talk().head;
        (head.title.clone(), head.folder.clone(), screen.focus)
    };
    let (harbor_name, other_name) = (harbor.to_string_lossy(), other.to_string_lossy());
    let shown = ask(Ask::Latest, &harbor);
    assert_eq!(
        shown,
        (
            "New here".into(),
            harbor_name.clone().into(),
            Focus::Composer
        )
    );
    assert_eq!(
        ask(Ask::Here, &harbor).0,
        "New here",
        "it is of this folder"
    );
    let shown = ask(Ask::Here, &other);
    assert_eq!(shown, (String::new(), other_name.into(), Focus::Composer));
    assert_eq!(ask(Ask::Latest, &other).0, "There");
    assert_eq!(ask(Ask::List, &harbor).2, Focus::Threads);
    assert_eq!(ask(Ask::Any, &harbor).2, Focus::Threads, "as it was");
    assert_eq!(ask(Ask::Here, &harbor.join("gone")).0, "There");
}
