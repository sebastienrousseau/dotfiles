// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What each key and click does.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::{AGENT, Stage, click, hides, press, send, settle, shows, wait};
use crate::changes::File;
use crate::provider::{Kind, Progress, Tool};
use crate::threads::Item;
use petitcarnets::style::Style;
use petitcarnets::testing::TestProgram;
use petitcarnets::{Key, KeyCode, KeyMod};
use std::time::Duration;

/// A thread with these items, opened.
fn thread(stage: &Stage, items: &[Item]) -> TestProgram<Screen> {
    let store = stage.world().store;
    store.save(&Stage::head("a", "Kept", 60)).unwrap();
    store.append("a", items).unwrap();
    let mut test = stage.open(120, 40);
    click(&mut test, "Kept");
    test
}

fn long_page(test: &mut TestProgram<Screen>) {
    let lines: Vec<String> = (0..100).map(|n| format!("row {n}.")).collect();
    test.model()
        .news
        .send(News::Page("All of it".into(), lines.join("\n")));
    wait(test, "row 0.");
}

#[test]
fn a_long_page_is_read_with_the_keys() {
    let stage = Stage::new("");
    let mut test = stage.open(100, 24);
    long_page(&mut test);
    let first = |test: &TestProgram<Screen>| {
        let page = test.model().page.as_ref();
        page.map(|p| p.from)
    };
    let last = first(&test).map(|_| {
        test.press(Key::new(KeyCode::End));
        first(&test).unwrap()
    });
    let last = last.unwrap();
    shows(&test, "row 99.");
    assert!((70..100).contains(&last));
    let rows = 100 - last;
    for (key, at) in [
        ("j", last),
        ("k", last - 1),
        ("up", last - 2),
        ("down", last - 1),
        ("b", last - 1 - rows),
        ("pgup", last - 1 - 2 * rows),
        (" ", last - 1 - rows),
        ("g", 0),
        ("k", 0),
        ("G", last),
    ] {
        if key.chars().count() == 1 {
            test.type_text(key);
        } else {
            press(&mut test, key);
        }
        assert_eq!(first(&test), Some(at), "{key}");
    }
    test.press(Key::new(KeyCode::Home));
    test.press(Key::new(KeyCode::PgDown));
    assert_eq!(first(&test), Some(rows));
    test.bytes("\x1b[<65;50;10M");
    assert_eq!(first(&test), Some(rows + 3), "the wheel, down");
    test.bytes("\x1b[<64;50;10M");
    assert_eq!(first(&test), Some(rows), "the wheel, up");
    test.type_text("x");
    assert_eq!(first(&test), Some(rows), "a slip does not close it");
    test.type_text("q");
    assert_eq!(first(&test), None, "q closes it");
    long_page(&mut test);
    press(&mut test, "ctrl+c");
    assert!(first(&test).is_none() && !test.is_finished());
}

#[test]
fn a_page_without_a_line_says_that_the_changes_are_gone() {
    let stage = Stage::new("");
    let mut test = stage.open(100, 24);
    test.model()
        .news
        .send(News::Page("Changes".into(), String::new()));
    wait(&mut test, "These changes are no longer kept.");
}

#[test]
fn the_last_message_comes_back_to_be_changed() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 30);
    press(&mut test, "up");
    shows(&test, "What should we build");
    let items = [
        Item::User("the first".into()),
        Item::User("the last".into()),
        Item::Agent("an answer".into()),
    ];
    let mut test = thread(&stage, &items);
    press(&mut test, "up");
    assert_eq!(test.model().composer.value(), "the last");
    press(&mut test, "up");
    assert_eq!(test.model().composer.value(), "the last");
}

#[test]
fn a_message_can_have_more_than_one_line() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 30);
    test.type_text("a");
    test.press(Key::new(KeyCode::Enter).with_mods(KeyMod::ALT));
    test.type_text("b");
    press(&mut test, "ctrl+j");
    test.type_text("c");
    assert_eq!(test.model().composer.value(), "a\nb\nc");
}

#[test]
fn the_list_is_walked_with_the_keys() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for (id, title, ago) in [("a", "One", 1), ("b", "Two", 2), ("c", "Six", 3)] {
        store.save(&Stage::head(id, title, ago)).unwrap();
    }
    let mut test = stage.open(120, 30);
    press(&mut test, "alt+down");
    shows(&test, "harbor / One");
    for (key, title) in [
        (KeyCode::Down, "Two"),
        (KeyCode::Down, "Six"),
        (KeyCode::Down, "Six"),
        (KeyCode::Up, "Two"),
        (KeyCode::Up, "One"),
        (KeyCode::Up, "One"),
    ] {
        test.press(Key::new(key).with_mods(KeyMod::ALT));
        shows(&test, &format!("harbor / {title}"));
    }
    press(&mut test, "tab");
    for key in ["down", "down", "down", "up"] {
        press(&mut test, key);
    }
    test.press(Key::new(KeyCode::F(5)));
    press(&mut test, "enter");
    shows(&test, "harbor / Two");
    press(&mut test, "tab");
    test.type_text("sixx");
    shows(&test, "No thread found");
    press(&mut test, "enter");
    shows(&test, "harbor / Two");
    press(&mut test, "backspace");
    press(&mut test, "enter");
    shows(&test, "harbor / Six");
    for close in ["tab", "esc"] {
        press(&mut test, "tab");
        test.type_text("one");
        press(&mut test, close);
        test.type_text("w");
        assert_eq!(test.model().composer.value(), "w", "{close}");
        press(&mut test, "backspace");
        shows(&test, "Two");
    }
}

#[test]
fn a_long_conversation_is_scrolled_down_again() {
    let lines: Vec<String> = (0..200).map(|n| format!("- line {n}")).collect();
    let mut test = thread(&Stage::new(""), &[Item::Agent(lines.join("\n"))]);
    press(&mut test, "pgup");
    hides(&test, "line 199");
    test.press(Key::new(KeyCode::PgDown));
    shows(&test, "line 199");
}

/// A call, and what came of it.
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
fn the_work_of_a_turn_is_opened_and_closed() {
    let items = [
        Item::User("go".into()),
        Item::Thought("a thought".into()),
        tool(Kind::Read, "a.rs", ""),
        tool(Kind::Fetch, "example.com", ""),
        tool(Kind::Other, "ask_somebody", ""),
        tool(Kind::Run, "make", "it was made"),
        Item::Agent("done".into()),
        Item::Worked(3),
    ];
    let mut test = thread(&Stage::new(""), &items);
    hides(&test, "Read a.rs");
    press(&mut test, "ctrl+o");
    for part in [
        "a thought",
        "Read a.rs",
        "Fetch example.com",
        "✓ ask_somebody",
        "Run make",
    ] {
        shows(&test, part);
    }
    click(&mut test, "Run make");
    shows(&test, "it was made");
    click(&mut test, "Run make");
    hides(&test, "it was made");
    press(&mut test, "ctrl+o");
    hides(&test, "Read a.rs");
    let mut test = thread(&Stage::new(""), &[]);
    press(&mut test, "ctrl+o");
    shows(&test, "harbor / Kept");
}

#[test]
fn many_changed_files_are_counted_and_each_can_be_opened() {
    let file = |n: u64| File {
        path: format!("f{n}.txt"),
        added: n,
        removed: 0,
    };
    let tree = "a".repeat(40);
    let changes = |count| {
        let files = (0..count).map(file).collect();
        [Item::Changes(tree.clone(), tree.clone(), files)]
    };
    let mut test = thread(&Stage::new(""), &changes(23));
    shows(&test, "… and 3 more");
    let title = |test: &TestProgram<Screen>| {
        let page = test.model().page.as_ref();
        page.map(|p| p.title.clone())
    };
    for (what, page) in [
        ("f7.txt", "f7.txt"),
        ("23 changed files", "Changes"),
        ("… and 3 more", "f20.txt"),
    ] {
        click(&mut test, what);
        wait(&mut test, "esc back");
        assert_eq!(title(&test).as_deref(), Some(page));
        press(&mut test, "esc");
    }
    let mut test = thread(&Stage::new(""), &changes(1));
    click(&mut test, "1 changed file");
    wait(&mut test, "esc back");
    assert_eq!(title(&test).as_deref(), Some("f0.txt"));
}

#[test]
fn the_box_is_clicked_to_write_in_it() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 30);
    press(&mut test, "tab");
    click(&mut test, "╭");
    test.type_text("w");
    assert_eq!(test.model().composer.value(), "w");
}

#[test]
fn the_colours_follow_the_ground_of_the_terminal() {
    let stage = Stage::new("");
    let mut world = stage.world();
    world.plain = false;
    let mut test = TestProgram::new(Screen::new(world, ""), 120, 30);
    let ink = |test: &TestProgram<Screen>| {
        let screen = test.screen();
        let cell = screen.cell(1, 1).unwrap();
        cell.style().clone()
    };
    test.bytes("\x1b]11;rgb:0000/0000/0000\x07");
    let on_dark = ink(&test);
    test.bytes("\x1b]11;rgb:ffff/ffff/ffff\x07");
    let on_light = ink(&test);
    assert_ne!(on_dark, on_light);
    // Green is lighter to the eye than blue.
    test.bytes("\x1b]11;rgb:0000/0000/ffff\x07");
    assert_eq!(ink(&test), on_dark);
    test.bytes("\x1b]11;rgb:0000/ffff/0000\x07");
    assert_eq!(ink(&test), on_light);
    test.bytes("\x1b]11;rgb:ffff/0000/0000\x07");
    assert_eq!(ink(&test), on_dark);
    // A little red or blue decides beside green, and the middle grey is light.
    for (ground, is_light) in [
        ("ffff/5a5a/0000", true),
        ("0000/5a5a/0000", false),
        ("0000/c8c8/6e6e", true),
        ("0000/c8c8/0000", false),
        ("8080/8080/8080", true),
        ("7f7f/7f7f/7f7f", false),
    ] {
        test.bytes(format!("\x1b]11;rgb:{ground}\x07"));
        let wanted = if is_light { &on_light } else { &on_dark };
        assert_eq!(&ink(&test), wanted, "{ground}");
    }
}

#[test]
fn a_terminal_without_colours_stays_without_them_on_any_ground() {
    let mut test = Stage::new("").open(120, 30);
    let ink = |test: &TestProgram<Screen>| {
        let screen = test.screen();
        screen.cell(1, 1).unwrap().style().clone()
    };
    let before = ink(&test);
    for ground in ["0000/0000/0000", "ffff/ffff/ffff"] {
        test.bytes(format!("\x1b]11;rgb:{ground}\x07"));
        assert_eq!(ink(&test), before, "{ground}");
    }
}

#[test]
fn a_page_in_a_low_window_is_turned_by_the_rows_it_shows() {
    let mut test = Stage::new("").open(100, 16);
    long_page(&mut test);
    let shown = (0..100).filter(|n| test.screen().text().contains(&format!("row {n}.")));
    let shown = shown.count();
    press(&mut test, "pgdown");
    assert_eq!(test.model().page.as_ref().unwrap().from, shown);
}

#[test]
fn keys_with_a_use_in_an_empty_box_do_not_have_it_in_a_full_one() {
    let mut test = thread(&Stage::new(""), &[Item::User("the last".into())]);
    test.type_text("w");
    press(&mut test, "up");
    press(&mut test, "tab");
    test.type_text("x");
    assert_eq!(test.model().focus, Focus::Composer);
    let draft = test.model().composer.value();
    assert!(draft.starts_with('w') && draft.ends_with('x'), "{draft:?}");
}

#[test]
fn a_click_on_a_question_that_only_just_came_is_no_yes() {
    let stage = Stage::new(AGENT);
    for allow in ["[y Allow once]", "[a Allow for this session]"] {
        let mut test = stage.open(120, 40);
        send(&mut test, "ask me");
        wait(&mut test, "Approval needed");
        click(&mut test, allow);
        shows(&test, "Approval needed");
        settle(&mut test);
        click(&mut test, allow);
        wait(&mut test, "It ran.");
    }
    let mut test = stage.open(120, 40);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    click(&mut test, "[n Decline]");
    wait(&mut test, "I leave it.");
}

#[test]
fn the_colours_follow_the_terminal_when_the_person_is_back() {
    let stage = Stage::new("");
    let mut world = stage.world();
    world.plain = false;
    let mut test = TestProgram::new(Screen::new(world, ""), 80, 24);
    let (dark, light) = (Theme::new(true, ""), Theme::new(false, ""));
    assert_eq!(test.model().theme, dark);
    // A tmux that had no window at the start has one now.
    for (sent, answer, then) in [
        ("\x1b[I", "\x1b]11;rgb:f2f2/ecec/e3e3\x1b\\", light),
        ("\x1b[?997;1n", "\x1b]11;rgb:0d0d/0d0d/1818\x1b\\", dark),
    ] {
        let before = test.output().len();
        test.bytes(sent);
        let asked = String::from_utf8_lossy(&test.output()[before..]).contains("]11;?");
        assert!(asked, "{sent:?}");
        test.bytes(answer);
        assert_eq!(test.model().theme, then, "{sent:?}");
        let the_box = test.model().composer.styles().focused;
        assert_eq!(
            (the_box.placeholder, the_box.cursor_line),
            (then.muted, Style::new())
        );
    }
}

#[test]
fn a_late_answer_of_a_tmux_around_is_asked_for_again() {
    let stage = Stage::new("");
    let asks_again = |plain: bool| {
        let mut world = stage.world();
        world.plain = plain;
        let mut test = TestProgram::new(Screen::new(world, ""), 80, 24);
        // The change is reported, and the tmux still tells the old ground.
        test.bytes("\x1b[?997;2n\x1b]11;rgb:0d0d/0d0d/1818\x1b\\");
        let before = test.output().len();
        test.advance(Duration::from_millis(400));
        String::from_utf8_lossy(&test.output()[before..]).contains("]11;?")
    };
    assert!(asks_again(false));
    assert!(!asks_again(true), "without colours there is nothing to ask");
}

/// `world` with colours, in the tmux it stays in, at `now`.
fn coloured(stage: &Stage, now: fn() -> u64) -> TestProgram<Screen> {
    let mut world = stage.world();
    (world.plain, world.now) = (false, now);
    world.stays_in = Some("tmux".into());
    TestProgram::new(Screen::new(world, ""), 120, 40)
}

#[test]
fn a_terminal_that_says_nothing_is_asked_through_the_tmux() {
    use std::sync::atomic::{AtomicU64, Ordering};
    static NOW: AtomicU64 = AtomicU64::new(1000);
    let stage = Stage::new("");
    let mut test = coloured(&stage, || NOW.load(Ordering::Relaxed));
    let around = "\x1bPtmux;\x1b\x1b]11;?\x1b\x1b\\\x1b\\";
    let sends = |test: &mut TestProgram<Screen>, typed: &str| {
        let before = test.output().len();
        test.bytes(typed);
        String::from_utf8_lossy(&test.output()[before..]).contains(around)
    };
    assert!(sends(&mut test, "\x1b[I"), "the person is back");
    let before = test.output().len();
    test.advance(Duration::from_millis(400));
    let asked = String::from_utf8_lossy(&test.output()[before..]).into_owned();
    assert!(asked.contains("]11;?"), "then the tmux, which knows by now");
    assert!(!sends(&mut test, "a"), "it was asked a moment ago");
    NOW.store(1002, Ordering::Relaxed);
    assert!(sends(&mut test, "b"), "a key, a while later");
    assert!(!sends(&mut test, "c"));
    // tmux 3.6 reports a change for each answer that the terminal gives: to
    // ask it again would never end.
    let before = test.output().len();
    for _ in 0..3 {
        assert!(
            !sends(&mut test, "\x1b[?997;1n"),
            "the echo of the question"
        );
    }
    let asked = String::from_utf8_lossy(&test.output()[before..]).into_owned();
    assert!(
        asked.contains("]11;?"),
        "the tmux is asked, which knows by now"
    );
    NOW.store(1004, Ordering::Relaxed);
    assert!(sends(&mut test, "\x1b[?997;2n"), "a change, a while later");
    assert!(!sends(&mut test, "\x1b[?997;2n"), "and its echo");
    assert!(
        sends(&mut test, "\x1b[I"),
        "a person who is back is no echo"
    );
}
