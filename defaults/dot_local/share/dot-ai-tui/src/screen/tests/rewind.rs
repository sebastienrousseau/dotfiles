// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Going back to an earlier point: the files, the conversation, or both.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::*;
use crate::threads::Item;
use crate::undo::Undone;
use petitcarnets::testing::TestProgram;
use std::fs;

/// An agent that writes what it is told into a file, by a command, and adds
/// it to a log of its own.
const WRITER: &str = r#"
end() { printf '{"type":"result","subtype":"success"}\n'; }
while read -r line; do
  case "$line" in
    *initialize*|*interrupt*) end ;;
    *'"user"'*nothing*) end ;;
    *'"user"'*)
      word=${line#*'"content":"'}; word=${word%%'"'*}
      echo "$word" >>work.txt; echo "$word" >"$word.txt"; end ;;
  esac
done
"#;

fn read(stage: &Stage, name: &str) -> String {
    let file = stage.folder.path.join("harbor").join(name);
    fs::read_to_string(file).unwrap_or_default()
}

/// Until no agent works, and the files are counted or back.
fn rest(test: &mut TestProgram<Screen>) {
    for _ in 0..4000 {
        let at_rest = |l: &Live| !l.talk.is_busy() && !l.counting;
        if test.model().live.iter().all(at_rest) {
            return;
        }
        std::thread::sleep(Duration::from_millis(5));
        test.advance(Duration::from_millis(5));
    }
    panic!("it still works:\n{}", text(test));
}

/// A thread with three turns, of which the last changed nothing.
fn three_turns(stage: &Stage) -> TestProgram<Screen> {
    git(stage);
    let mut test = stage.open(120, 40);
    for message in ["one", "two", "nothing"] {
        send(&mut test, message);
        rest(&mut test);
    }
    assert_eq!(read(stage, "work.txt"), "one\ntwo\n");
    test
}

/// Opens the menu, and chooses the entry with `label`.
fn choose(test: &mut TestProgram<Screen>, label: &str) {
    let menu = test.model().menu.as_ref().expect("a menu is open");
    let labels: Vec<String> = menu.found().iter().map(|e| e.label.clone()).collect();
    let place = labels.iter().position(|l| l == label);
    let place = place.unwrap_or_else(|| panic!("no {label:?} in {labels:?}"));
    for _ in 0..place {
        press(test, "down");
    }
    press(test, "enter");
}

/// The thread that goes on from an earlier point has a file and a session of
/// its own, and is no archived one, whatever the old thread was.
#[test]
fn what_goes_on_from_an_earlier_point_is_a_thread_of_its_own() {
    let stage = Stage::new("");
    let mut head = Stage::head("a", "Kept", 60);
    head.session = "its-session".into();
    head.settled = true;
    let store = stage.world().store;
    store.save(&head).unwrap();
    let said = [Item::User("one".into()), Item::User("two".into())];
    store.append("a", &said).unwrap();
    let mut test = stage.open(120, 50);
    command(&mut test, "archive");
    click(&mut test, "Kept");
    assert_eq!(test.model().talk().head, head);
    press(&mut test, "esc");
    press(&mut test, "esc");
    choose(&mut test, "two");
    let head = &test.model().talk().head;
    assert_eq!(test.model().composer.value(), "two");
    assert_eq!((&*head.id, &*head.session), ("", ""));
    assert!(!head.settled);
}

#[test]
fn the_files_and_the_conversation_go_back_and_forth() {
    let stage = Stage::new(WRITER);
    let mut test = three_turns(&stage);
    press(&mut test, "esc");
    shows(&test, "Esc again goes back to an earlier point.");
    press(&mut test, "esc");
    shows(&test, "Go back to before");
    choose(&mut test, "two");
    shows(&test, "What goes back?");
    choose(&mut test, "The files and the conversation");
    rest(&mut test);
    assert_eq!(
        (read(&stage, "work.txt"), read(&stage, "two.txt")),
        ("one\n".into(), String::new())
    );
    let screen = test.model();
    assert_eq!(screen.composer.value(), "two", "to say it in other words");
    let said = |i: &&Item| matches!(i, Item::User(_));
    assert_eq!(screen.talk().items.iter().filter(said).count(), 1);
    let store = stage.world().store;
    let archived: Vec<Head> = store.heads().into_iter().filter(|h| h.settled).collect();
    assert_eq!(archived.len(), 1);
    assert_eq!(
        store.items(&archived[0].id).iter().filter(said).count(),
        3,
        "nothing is lost"
    );
    // And forth again: the last change of files is that of going back.
    press(&mut test, "ctrl+c");
    command(&mut test, "undo");
    choose(&mut test, "Only the last change of files");
    rest(&mut test);
    assert_eq!(read(&stage, "work.txt"), "one\ntwo\n");
    assert_eq!(read(&stage, "two.txt"), "two\n");
}

#[test]
fn the_conversation_alone_goes_back() {
    let stage = Stage::new(WRITER);
    let mut test = three_turns(&stage);
    command(&mut test, "rewind");
    choose(&mut test, "nothing");
    assert!(
        test.model().menu.is_none(),
        "no file changed: there is nothing to ask"
    );
    assert_eq!(test.model().composer.value(), "nothing");
    press(&mut test, "ctrl+c");
    command(&mut test, "rewind");
    choose(&mut test, "one");
    choose(&mut test, "The conversation");
    assert_eq!(test.model().composer.value(), "one");
    assert_eq!(test.model().talk().items, []);
    assert_eq!(read(&stage, "work.txt"), "one\ntwo\n");
}

#[test]
fn the_files_alone_go_back_and_the_persons_own_stay() {
    let stage = Stage::new(WRITER);
    let mut test = three_turns(&stage);
    fs::write(stage.folder.path.join("harbor/work.txt"), "mine\n").unwrap();
    command(&mut test, "rewind");
    choose(&mut test, "one");
    choose(&mut test, "The files");
    // Until then a message waits in line.
    send(&mut test, "three");
    rest(&mut test);
    shows(
        &test,
        "2 files are as they were. Changed since, so left alone: work.txt.",
    );
    assert_eq!(read(&stage, "one.txt"), "");
    assert_eq!(read(&stage, "work.txt"), "mine\nthree\n");
    assert_eq!(stage.world().store.heads().len(), 1);
}

#[test]
fn files_that_cannot_go_back_say_why() {
    let stage = Stage::new(WRITER);
    let mut test = three_turns(&stage);
    fs::rename(
        stage.folder.path.join("harbor/.git"),
        stage.folder.path.join("git"),
    )
    .unwrap();
    command(&mut test, "rewind");
    choose(&mut test, "one");
    choose(&mut test, "The files and the conversation");
    rest(&mut test);
    shows(
        &test,
        "The files stay as they are: this folder is in no git repository.",
    );
    assert_eq!(
        test.model().talk().items.len(),
        8,
        "nor does the conversation"
    );
}

#[test]
fn nothing_goes_back_under_an_agent_at_work() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "hello");
    finish(&mut test);
    command(&mut test, "clear");
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    click(&mut test, "hello");
    command(&mut test, "rewind");
    choose(&mut test, "hello");
    shows(
        &test,
        "An agent works in this folder: stop it first, or wait.",
    );
    assert_eq!(test.model().live.len(), 2);
}

#[test]
fn a_new_thread_has_nothing_to_go_back_to() {
    let mut test = Stage::new("").open(120, 40);
    press(&mut test, "esc");
    press(&mut test, "esc");
    assert!(test.model().menu.is_none());
}

#[test]
fn what_went_back_is_told_in_a_line() {
    let file = |path: &str| crate::changes::File {
        path: path.into(),
        added: 0,
        removed: 1,
    };
    let done = |files: usize, kept: &[&str], failed: Option<&str>| Undone {
        files: vec![file("a"); files],
        kept: kept.iter().map(|k| (*k).to_owned()).collect(),
        failed: failed.map(str::to_owned),
        ..Undone::default()
    };
    for (undone, want) in [
        (done(0, &[], None), "No file was put back."),
        (done(1, &[], None), "1 file is as it was."),
        (
            done(2, &["a", "b", "c", "d"], None),
            "2 files are as they were. Changed since, so left alone: a, b, c, ….",
        ),
        (
            done(1, &[], Some("no room")),
            "1 file is as it was. The rest was not: no room.",
        ),
    ] {
        assert_eq!(rewind::told(&undone), want);
    }
}
