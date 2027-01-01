// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The agents at work in the list: who needs the person, and a look at one.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::*;
use crate::changes::File;
use crate::conversation::State;
use crate::provider::{Kind, Progress, Question, Tool};
use crate::threads::Item;
use petitcarnets::KeyCode;
use petitcarnets::testing::TestProgram;

/// Two agents: one was asked first and waits for an answer, one works.
fn at_work(stage: &Stage) -> TestProgram<Screen> {
    let mut test = stage.open(120, 40);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    command(&mut test, "clear");
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    test
}

fn space(test: &mut TestProgram<Screen>) {
    test.type_text(" ");
}

/// The row that shows `what`, from the top.
fn row_of(test: &TestProgram<Screen>, what: &str) -> usize {
    let picture = text(test);
    let row = picture.lines().position(|l| l.contains(what));
    row.unwrap_or_else(|| panic!("no {what:?} in:\n{picture}"))
}

#[test]
fn who_needs_the_person_stands_first_with_the_reason() {
    let stage = Stage::new(AGENT);
    let store = stage.world().store;
    let mut pinned = Stage::head("p", "Kept in sight", 60);
    pinned.pinned = true;
    store.save(&pinned).unwrap();
    let test = at_work(&stage);
    let rows = [
        "Needs you",
        "Run make install",
        " Working   ",
        "Thinking",
        "Pinned",
    ];
    let rows = rows.map(|what| row_of(&test, what));
    assert!(rows.is_sorted(), "{rows:?}\n{}", text(&test));
    assert_eq!(test.model().window_title(), "(1) wait · dot ai");
}

#[test]
fn a_look_from_the_list_answers_and_comes_back() {
    let stage = Stage::new(AGENT);
    let mut test = at_work(&stage);
    press(&mut test, "tab");
    shows(&test, "space look");
    space(&mut test);
    shows(&test, "harbor / ask me");
    shows(&test, "esc back to the list");
    settle(&mut test);
    test.type_text("y");
    assert_eq!(test.model().focus, Focus::Threads);
    wait(&mut test, "It ran.");
}

#[test]
fn a_message_from_a_look_is_sent_and_the_list_is_back() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "hello");
    finish(&mut test);
    press(&mut test, "tab");
    space(&mut test);
    test.type_text("two words");
    press(&mut test, "enter");
    assert_eq!(test.model().focus, Focus::Threads);
    finish(&mut test);
    shows(&test, "two words");
}

#[test]
fn a_look_ends_with_esc_and_stops_nobody() {
    let stage = Stage::new(AGENT);
    let mut test = at_work(&stage);
    press(&mut test, "tab");
    press(&mut test, "down");
    space(&mut test);
    shows(&test, "harbor / wait");
    press(&mut test, "esc");
    let screen = test.model();
    assert_eq!(
        (screen.focus, screen.row),
        (Focus::Threads, 0),
        "who asks is next"
    );
    assert!(screen.live.iter().all(|l| l.talk.is_busy()));
}

#[test]
fn after_a_look_the_same_thread_is_chosen_when_nobody_asks() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for (id, title, ago) in [("a", "One", 1), ("b", "Two", 2)] {
        store.save(&Stage::head(id, title, ago)).unwrap();
    }
    let mut test = stage.open(120, 30);
    press(&mut test, "tab");
    press(&mut test, "down");
    space(&mut test);
    press(&mut test, "esc");
    assert_eq!((test.model().focus, test.model().row), (Focus::Threads, 1));
}

#[test]
fn a_new_thread_is_written_in_at_once_also_from_the_search() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 30);
    press(&mut test, "tab");
    assert_ne!(test.model().focus, Focus::Composer);
    click(&mut test, "+ New");
    test.type_text("hello");
    let model = test.model();
    assert_eq!(
        (model.composer.value().as_str(), model.search.as_str()),
        ("hello", "")
    );
}

#[test]
fn a_space_belongs_to_the_words_searched_for() {
    let stage = Stage::new("");
    stage
        .world()
        .store
        .save(&Stage::head("a", "One two", 1))
        .unwrap();
    let mut test = stage.open(120, 30);
    press(&mut test, "tab");
    test.type_text("one");
    space(&mut test);
    assert_eq!(
        (test.model().search.as_str(), test.model().looking),
        ("one ", false)
    );
}

#[test]
fn an_agent_is_stopped_in_the_list_and_a_thread_deleted_at_the_second_time() {
    let stage = Stage::new(AGENT);
    let store = stage.world().store;
    let mut test = stage.open(120, 40);
    press(&mut test, "tab");
    for key in ["ctrl+x", "ctrl+t", "ctrl+r"] {
        press(&mut test, key);
        assert!(test.model().menu.is_none(), "{key}: there is no thread");
    }
    press(&mut test, "esc");
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    press(&mut test, "tab");
    press(&mut test, "ctrl+x");
    finish(&mut test);
    assert_eq!(store.heads().len(), 1, "the first only stops");
    press(&mut test, "ctrl+x");
    shows(&test, "Ctrl+X again deletes this thread.");
    press(&mut test, "down");
    press(&mut test, "ctrl+x");
    assert_eq!(store.heads().len(), 1, "a key between them counts anew");
    press(&mut test, "ctrl+x");
    assert_eq!(store.heads().len(), 0);
}

#[test]
fn the_second_time_has_to_be_at_the_same_thread() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for (id, title, ago) in [("a", "One", 1), ("b", "Two", 2)] {
        store.save(&Stage::head(id, title, ago)).unwrap();
    }
    let mut test = stage.open(120, 30);
    press(&mut test, "tab");
    press(&mut test, "ctrl+x");
    press(&mut test, "down");
    press(&mut test, "ctrl+x");
    assert_eq!(store.heads().len(), 2);
}

#[test]
fn a_thread_is_pinned_and_renamed_in_the_list() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for (id, title, ago) in [("a", "One", 1), ("b", "Two", 2)] {
        store.save(&Stage::head(id, title, ago)).unwrap();
    }
    let mut test = stage.open(120, 30);
    press(&mut test, "tab");
    press(&mut test, "down");
    press(&mut test, "ctrl+t");
    assert_eq!(store.heads()[0].title, "Two");
    press(&mut test, "ctrl+r");
    shows(&test, "harbor / Two");
    shows(&test, "Write the new name of the thread");
    test.type_text("Better");
    shows(&test, "Enter uses this name");
    press(&mut test, "enter");
    assert_eq!(store.heads()[0].title, "Better");
}

#[test]
fn news_moves_the_threads_but_not_the_choice() {
    let go = r#"say "Working on it"; while [ ! -e "$0.go" ]; do sleep 0.01; done; end"#;
    let stage = Stage::new(&AGENT.replace(r#"say "Working on it""#, go));
    let store = stage.world().store;
    store.save(&Stage::head("a", "Quiet", 60)).unwrap();
    let mut test = stage.open(120, 40);
    send(&mut test, "wait");
    command(&mut test, "clear");
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    command(&mut test, "clear");
    press(&mut test, "tab");
    press(&mut test, "down");
    let chosen = |test: &TestProgram<Screen>| test.model().chosen_in_list();
    let before = chosen(&test);
    settle(&mut test);
    space(&mut test);
    press(&mut test, "left");
    press(&mut test, "esc");
    command(&mut test, "clear");
    press(&mut test, "tab");
    press(&mut test, "down");
    stage.folder.write("dot.go", "");
    wait(&mut test, "Done");
    assert_eq!(chosen(&test), before);
}

#[test]
fn what_an_agent_does_or_needs_is_one_line() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    let head = screen.talk().head.clone();
    let reason = |screen: &Screen| screen.reason(&head).unwrap_or_default();
    assert_eq!(reason(&screen), "", "at rest");
    screen.live[0].talk.state = State::Asking;
    assert_eq!(reason(&screen), "", "the question is not here yet");
    for (kind, want) in [
        (Kind::Run, "Run make"),
        (Kind::Edit, "Change make"),
        (Kind::Read, "Read make"),
        (Kind::Fetch, "Fetch make"),
        (Kind::Other, "make"),
    ] {
        screen.live[0].talk.questions = [Question {
            kind,
            title: "make".into(),
            id: "q".into(),
            detail: String::new(),
            lasting: false,
        }]
        .into();
        assert_eq!(reason(&screen), want);
    }
    screen.live[0].talk.state = State::Working;
    assert_eq!(reason(&screen), "Thinking");
    let tool = |title: &str, progress| {
        Item::Tool(Tool {
            title: title.into(),
            kind: Kind::Run,
            progress,
            id: title.into(),
            output: String::new(),
        })
    };
    screen.live[0].talk.items = vec![
        tool("make", Progress::Running),
        tool("ls", Progress::Done),
        Item::Agent("So".into()),
    ];
    assert_eq!(reason(&screen), "Run make");
}

#[test]
fn what_an_agent_did_is_one_line_until_it_was_seen() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    let head = screen.talk().head.clone();
    let reason = |screen: &Screen| screen.reason(&head).unwrap_or_default();
    screen.live[0].talk.items = vec![Item::Agent("So".into())];
    screen.live[0].unseen = true;
    screen.live[0].talk.state = State::Idle;
    assert_eq!(reason(&screen), "Answered");
    for (count, want) in [(1, "Changed 1 file"), (2, "Changed 2 files")] {
        let file = |n| File {
            path: format!("{n}.rs"),
            added: 1,
            removed: 1,
        };
        let files = (0..count).map(file).collect();
        let change = Item::Changes(String::new(), String::new(), files);
        screen.live[0].talk.items.extend([change, Item::Worked(3)]);
        assert_eq!(reason(&screen), want);
    }
    screen.live[0].talk.state = State::Failed;
    assert_eq!(reason(&screen), "", "it did not say why");
    let why = Item::Note("out of credit".into());
    screen.live[0].talk.items.push(why);
    assert_eq!(reason(&screen), "out of credit");
    screen.live[0].unseen = false;
    assert_eq!(reason(&screen), "", "it was seen");
}

#[test]
fn keys_that_say_nothing_change_nothing_in_the_list() {
    let mut test = Stage::new("").open(120, 30);
    press(&mut test, "tab");
    test.press(petitcarnets::Key::new(KeyCode::F(5)));
    assert_eq!(test.model().focus, Focus::Threads);
}

/// The threads whose agent was allowed to run what it asked for, in order.
fn those_who_ran(screen: &Screen) -> Vec<String> {
    let ran = Item::Agent("It ran.".into());
    let all = screen.live.iter().filter(|l| l.talk.items.contains(&ran));
    let mut ids: Vec<_> = all.map(|l| l.talk.head.id.clone()).collect();
    ids.sort();
    ids
}

/// Ten agents ask at once; each is answered from the list, in the order that
/// `seed` gives.
fn answer_ten(mut seed: usize) {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 50);
    for n in 0..10 {
        send(&mut test, &format!("ask {n}"));
        command(&mut test, "clear");
    }
    for _ in 0..4000 {
        if test.model().count_who_need_the_person() == 10 {
            break;
        }
        std::thread::sleep(Duration::from_millis(5));
        test.advance(Duration::from_millis(5));
    }
    press(&mut test, "left");
    let mut answered = Vec::new();
    // From above, from below and from the middle, while the others go on.
    for left in 0..10 {
        seed = (seed * 1_103 + 12_345) % 65_536;
        let place = (seed >> 4) % (10 - left);
        press(&mut test, "home");
        for _ in 0..place {
            press(&mut test, "down");
        }
        let chosen = test.model().chosen_in_list().expect("one is chosen");
        space(&mut test);
        settle(&mut test);
        let said = test.model().talk().head.clone();
        assert_eq!(said.id, chosen);
        test.type_text("y");
        answered.push(chosen);
        answered.sort();
        // Its reply comes a while after the answer was sent.
        for _ in 0..4000 {
            if those_who_ran(test.model()).len() > left {
                break;
            }
            std::thread::sleep(Duration::from_millis(5));
            test.advance(Duration::from_millis(5));
        }
        let ran = those_who_ran(test.model());
        assert_eq!(ran, answered, "{} was answered, and no other", said.title);
        let count = |s: &Screen| {
            s.live
                .iter()
                .filter(|l| l.talk.state == State::Asking)
                .count()
        };
        assert_eq!(count(test.model()), 9 - left, "the others still ask");
    }
}

#[test]
fn of_a_hundred_answers_each_reaches_the_agent_that_was_shown() {
    (1..=10).for_each(answer_ten);
}
