// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What is kept when the disk is full, when the person leaves, and when two
//! screens show one thread.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::{AGENT, Stage, finish, hides, press, send, settle, shows, wait};
use crate::threads::Item;
use petitcarnets::testing::TestProgram;
use std::fs::{self, Permissions};
use std::os::unix::fs::PermissionsExt;

fn said(stage: &Stage, id: &str) -> Vec<String> {
    let items = stage.world().store.items(id);
    let words = items.into_iter().filter_map(|item| match item {
        Item::User(text) | Item::Agent(text) | Item::Note(text) => Some(text),
        _ => None,
    });
    words.collect()
}

fn only_head(stage: &Stage) -> Head {
    let heads = stage.world().store.heads();
    assert_eq!(heads.len(), 1);
    heads[0].clone()
}

#[test]
fn what_was_said_while_the_disk_was_full_is_kept_later() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "first");
    finish(&mut test);
    let id = only_head(&stage).id;
    let log = stage.folder.at(&format!("threads/{id}.jsonl"));
    fs::set_permissions(&log, Permissions::from_mode(0o400)).unwrap();
    send(&mut test, "second");
    shows(&test, "This thread cannot be saved: ");
    finish(&mut test);
    fs::set_permissions(&log, Permissions::from_mode(0o600)).unwrap();
    send(&mut test, "third");
    finish(&mut test);
    let done = "Done **now**.";
    let all = ["first", done, "second", done, "third", done];
    assert_eq!(said(&stage, &id), all, "each once, in its order");
}

#[test]
fn a_line_of_the_list_that_could_not_be_saved_is_saved_later() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    let threads = stage.folder.path.join("threads");
    fs::write(&threads, "this is no folder").unwrap();
    screen.live[0].talk.head = Stage::head("a", "Kept", 60);
    screen.keep(0);
    assert!(screen.notice.starts_with("This thread cannot be saved: "));
    fs::remove_file(&threads).unwrap();
    screen.keep(0);
    assert_eq!(only_head(&stage).title, "Kept");
}

#[test]
fn an_answer_under_way_is_kept_when_the_person_leaves() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "wait please");
    wait(&mut test, "Working on it");
    press(&mut test, "ctrl+d");
    press(&mut test, "ctrl+d");
    assert!(test.is_finished());
    drop(test);
    let id = only_head(&stage).id;
    assert_eq!(
        said(&stage, &id),
        ["wait please", "Working on it", "Stopped"]
    );
}

/// Two screens, the second an hour later, that both show the only thread.
fn two_screens(stage: &Stage) -> (TestProgram<Screen>, TestProgram<Screen>) {
    let mut one = stage.open(120, 40);
    send(&mut one, "first");
    finish(&mut one);
    let mut world = stage.world();
    world.now = || 1_003_600;
    let screen = Screen::new(world, "");
    let link = screen.link();
    let mut two = TestProgram::new(screen, 120, 40);
    Screen::wake_with(&link, two.sender());
    press(&mut two, "tab");
    press(&mut two, "enter");
    (one, two)
}

#[test]
fn a_screen_keeps_what_the_other_screen_changed() {
    let stage = Stage::new(AGENT);
    let (mut one, mut two) = two_screens(&stage);
    super::stage::command(&mut one, "pin");
    let mut head = only_head(&stage);
    assert!(head.pinned);
    head.title = "Renamed elsewhere".into();
    stage.world().store.save(&head).unwrap();
    send(&mut two, "from two");
    finish(&mut two);
    super::stage::command(&mut two, "archive");
    let head = only_head(&stage);
    assert_eq!(
        (head.pinned, head.settled, head.title.as_str()),
        (true, true, "Renamed elsewhere")
    );
    assert_eq!(head.updated, 1_003_600);
    // And back: what the first screen has still is not what counts.
    super::stage::command(&mut one, "pin");
    let head = only_head(&stage);
    assert_eq!((head.pinned, head.settled), (false, true));
    assert_eq!(head.updated, 1_003_600);
}

#[test]
fn a_thread_taken_up_again_is_as_the_other_screen_left_it() {
    let stage = Stage::new(AGENT);
    let store = stage.world().store;
    store.save(&Stage::head("a", "Old", 60)).unwrap();
    let mut test = stage.open(120, 40);
    let mut head = Stage::head("a", "New", 50);
    head.session = "later".into();
    store.save(&head).unwrap();
    press(&mut test, "tab");
    press(&mut test, "enter");
    assert_eq!(test.model().talk().head, head);
}

#[test]
fn a_turn_that_was_cut_off_says_so_and_the_thread_goes_on() {
    let stage = Stage::new(AGENT);
    let store = stage.world().store;
    let mut head = Stage::head("cut", "Cut off", 60);
    head.folder = stage.world().folder.to_string_lossy().into_owned();
    head.session = "s1".into();
    store.save(&head).unwrap();
    store
        .append(
            "cut",
            &[Item::User("one".into()), Item::Agent("I be".into())],
        )
        .unwrap();
    let mut test = stage.open(120, 40);
    press(&mut test, "left");
    press(&mut test, "enter");
    shows(&test, "This turn was cut off, or another window has it.");
    send(&mut test, "go on");
    finish(&mut test);
    shows(&test, "Cut off here");
    let log = std::fs::read_to_string(stage.folder.path.join("dot.log")).unwrap();
    assert!(log.contains("--resume s1"), "{log}");
    // A turn that ended says nothing.
    let mut test = stage.open(120, 40);
    press(&mut test, "left");
    press(&mut test, "enter");
    hides(&test, "cut off, or");
}

#[test]
fn only_the_latest_agents_with_nothing_to_do_stay_loaded() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    let loaded = |screen: &Screen| -> Vec<String> {
        let all = screen.live.iter().filter(|l| l.process.is_some());
        all.map(|l| l.talk.head.title.clone()).collect()
    };
    send(&mut test, "wait here");
    wait(&mut test, "Working on it");
    // No digits: the folder of a test has some, and is searched too.
    let all = ["ant", "bee", "cow", "dog", "elk", "fox", "gnu"];
    for name in all {
        test.type_text("/clear");
        press(&mut test, "enter");
        send(&mut test, name);
        for _ in 0..4000 {
            let live = test.model().live.last().unwrap();
            if !live.talk.is_busy() && !live.counting {
                break;
            }
            std::thread::sleep(Duration::from_millis(5));
            test.advance(Duration::from_millis(5));
        }
    }
    // The one at work, the one shown, and four at rest.
    let want = ["wait here", "cow", "dog", "elk", "fox", "gnu"];
    assert_eq!(loaded(test.model()), want);
    // One that rests goes on with what it knew.
    press(&mut test, "left");
    test.type_text("ant");
    press(&mut test, "enter");
    send(&mut test, "and more");
    for _ in 0..4000 {
        if !test.model().talk().is_busy() {
            break;
        }
        std::thread::sleep(Duration::from_millis(5));
        test.advance(Duration::from_millis(5));
    }
    let log = fs::read_to_string(stage.folder.path.join("dot.log")).unwrap();
    assert!(log.lines().last().unwrap().contains("--resume s1"), "{log}");
}

/// Waits until the thread opened last has nothing to do.
fn rest(test: &mut TestProgram<Screen>) {
    for _ in 0..4000 {
        let live = test.model().live.last().unwrap();
        if !live.talk.is_busy() && !live.counting {
            return;
        }
        std::thread::sleep(Duration::from_millis(5));
        test.advance(Duration::from_millis(5));
    }
}

#[test]
fn a_thread_that_rests_is_read_again_from_disk_when_it_is_shown() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    // No digits: the folder of a test has some, and is searched too.
    let all = [
        "ant", "bee", "cow", "dog", "elk", "fox", "gnu", "hen", "ibex",
    ];
    for name in all {
        send(&mut test, name);
        rest(&mut test);
        test.type_text("/clear");
        press(&mut test, "enter");
    }
    let open = test.model().live.iter().map(|l| l.talk.head.title.clone());
    let open: Vec<String> = open.filter(|t| !t.is_empty()).collect();
    // Four at rest, and the one that was shown when the last turn ended.
    assert_eq!(open, all[4..]);
    assert_eq!(test.model().heads.len(), 9, "all stay in the list");
    press(&mut test, "left");
    test.type_text("bee");
    press(&mut test, "enter");
    settle(&mut test);
    assert_eq!(test.model().talk().head.title, "bee");
    let ran = |i: &Item| matches!(i, Item::Agent(_));
    assert!(test.model().talk().items.iter().any(ran));
}
