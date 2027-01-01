// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What stands above the box, row by row, and in the menus and the list.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::frame::Part;
use super::menu::{Choice, Entry, Menu, Source};
use super::stage::{AGENT, Stage, press, send, shows, text, wait};
use crate::conversation::Step;
use crate::process::Signal;
use crate::provider::{Kind, Question};
use petitcarnets::style::strip_ansi;

fn screen() -> Screen {
    Screen::new(Stage::new("").world(), "")
}

/// A question whose text has as many `lines`.
fn question(lines: usize) -> Question {
    let text: Vec<String> = (0..lines).map(|n| format!("line {n}")).collect();
    Question {
        kind: Kind::Run,
        id: String::new(),
        title: text.join("\n"),
        detail: String::new(),
        lasting: true,
    }
}

/// The rows of a question of `lines` where there are `rows`, `columns` wide.
fn asked(lines: usize, rows: usize, columns: usize) -> Vec<String> {
    let mut screen = screen();
    let question = question(lines);
    screen.live[0].talk.questions.push_back(question.clone());
    let mut part = Part::new(columns);
    screen.question_rows(&question, rows, &mut part);
    plain(&part)
}

/// The lines without their paint and the blanks at their ends.
fn plain(part: &Part) -> Vec<String> {
    let line = |l: &String| strip_ansi(l).trim_end().to_owned();
    part.lines.iter().map(line).collect()
}

#[test]
fn a_question_that_just_fits_is_shown_whole() {
    let last = |lines: usize| {
        let rows = asked(lines, 20, 100);
        rows[rows.len() - 3].trim().to_owned()
    };
    assert_eq!(last(10), "line 9");
    assert_eq!(last(11), "… v shows 2 more");
}

#[test]
fn only_a_high_window_has_a_blank_row_below_a_question_or_menu() {
    let menu = screen().agent_menu();
    for rows in [11, 12, 13] {
        let has_blank = rows > 12;
        assert_eq!(asked(1, rows, 100).last().unwrap() == "", has_blank);
        let mut part = Part::new(100);
        screen().menu_rows(&menu, rows, &mut part);
        assert_eq!(plain(&part).last().unwrap() == "", has_blank, "{rows}");
    }
}

#[test]
fn the_answers_are_long_where_they_just_fit() {
    for (columns, first, rows) in [
        (
            55,
            "[y Allow once]  [a Allow for this session]  [n Decline]",
            1,
        ),
        (54, "[y Once]  [a Session]  [n Decline]", 1),
        (34, "[y Once]  [a Session]  [n Decline]", 1),
        (33, "[y Once]", 3),
    ] {
        let lines = asked(1, 12, columns);
        assert_eq!(lines[2].trim(), first, "{columns}");
        assert_eq!(lines.len(), 2 + rows, "{columns}");
    }
}

#[test]
fn what_waits_leaves_a_row_to_the_conversation() {
    let mut screen = screen();
    screen.live[0].talk.queue = ["one", "two", "three", "four"].map(String::from).into();
    for (rows, wanted) in [(4, 0), (5, 1), (6, 2), (7, 3), (20, 3)] {
        let mut part = Part::new(100);
        for _ in 0..3 {
            part.line("");
        }
        screen.queue_rows(rows, &mut part);
        assert_eq!(part.lines.len(), 3 + wanted, "{rows}");
    }
}

#[test]
fn enter_says_what_it_does_to_an_agent_that_works() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    test.type_text("more");
    shows(&test, "⏎ send");
    let mut screen = screen();
    screen.live[0].talk.head.agent = "aider".into();
    screen.live[0].talk = Conversation::new(screen.talk().head.clone(), Vec::new());
    let _ = screen.live[0].talk.send("go");
    screen.composer.set_value("more");
    assert_eq!(strip_ansi(&screen.settings().1), "⏎ next");
}

#[test]
fn a_menu_of_files_says_whether_they_are_still_read() {
    let mut screen = screen();
    let said = |screen: &Screen| {
        let mut part = Part::new(100);
        let mut menu = Menu::new("Files", Source::Word('@'), Vec::new());
        menu.narrow("x");
        screen.menu_rows(&menu, 5, &mut part);
        plain(&part)[1].trim().to_owned()
    };
    assert_eq!(said(&screen), "Reading the files…");
    screen.files = vec!["a.txt".into()];
    assert_eq!(said(&screen), "Nothing found");
}

#[test]
fn the_keys_of_a_menu_are_named_where_there_is_room() {
    let screen = screen();
    for (columns, is_long) in [(49, false), (50, true)] {
        let mut part = Part::new(columns);
        screen.menu_rows(&screen.agent_menu(), 5, &mut part);
        assert_eq!(part.lines[0].contains("enter choose"), is_long, "{columns}");
    }
}

#[test]
fn what_begins_with_the_word_typed_comes_first_in_a_menu() {
    let entry = |label: &str| Entry::new(label, "", Choice::Insert(label.into()));
    let all = ["my-queue", "src/queue.ts", "queue/mine"].map(entry);
    let mut menu = Menu::new("Files", Source::Own, all.into());
    menu.narrow("que");
    let labels: Vec<&str> = menu.found().iter().map(|e| &*e.label).collect();
    assert_eq!(labels, ["src/queue.ts", "queue/mine", "my-queue"]);
}

#[test]
fn the_agent_of_the_thread_is_marked_in_its_menu() {
    let mut part = Part::new(100);
    screen().menu_rows(&screen().agent_menu(), 9, &mut part);
    let marked = |l: &&String| l.contains("in use");
    let marked: Vec<&String> = part.lines.iter().filter(marked).collect();
    assert!(marked.len() == 1 && marked[0].contains("Claude Code"));
}

#[test]
fn a_menu_for_a_word_keeps_its_place_until_the_word_changes() {
    let mut screen = screen();
    let row = |screen: &Screen| screen.menu.as_ref().map(|m| (m.title.clone(), m.row));
    screen.files = vec!["a1".into(), "a2".into()];
    screen.composer.set_value("@a");
    screen.follow_word();
    screen.menu.as_mut().unwrap().move_by(1);
    screen.follow_word();
    assert_eq!(row(&screen), Some(("Files".into(), 1)));
    screen.composer.set_value("$r");
    screen.follow_word();
    assert_eq!(row(&screen), Some(("Skills".into(), 0)));
}

#[test]
fn a_command_typed_in_the_box_is_not_left_there() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 30);
    test.type_text("/hide");
    press(&mut test, "enter");
    assert_eq!(test.model().composer.value(), "");
    test.type_text("a draft");
    press(&mut test, "alt+p");
    press(&mut test, "enter");
    assert!(test.model().menu.is_none(), "{}", text(&test));
    assert_eq!(test.model().composer.value(), "a draft");
}

#[test]
fn access_is_offered_only_for_an_agent_that_has_it() {
    let mut screen = screen();
    for (agent, has_access) in [("claude", true), ("aider", false)] {
        screen.live[0].talk.head.agent = agent.into();
        assert_eq!(screen.offers(Command::Access), has_access, "{agent}");
    }
}

#[test]
fn of_many_threads_only_those_near_the_chosen_one_are_drawn() {
    let screen = screen();
    let heads: Vec<Head> = (0..99)
        .map(|n| Stage::head(&n.to_string(), "T", 60))
        .collect();
    let found: Vec<&Head> = heads.iter().collect();
    let drawn = |chosen| screen.list(&found, chosen, 10, true, 30).0.lines.len();
    assert_eq!([drawn(0), drawn(50)], [10, 20]);
}

#[test]
fn an_agent_that_was_stopped_is_not_heard_any_more() {
    let mut screen = screen();
    screen.runs = 4;
    screen.live[0].run = 4;
    screen.take(0, vec![Step::End]);
    assert_eq!((screen.runs, screen.live[0].run), (5, 5));
    screen.live[0].talk.state = crate::conversation::State::Working;
    let _ = screen.hear(vec![News::Agent(4, Signal::Line("late".into()))]);
    assert_eq!(screen.talk().items, []);
}

#[test]
fn a_thread_learns_its_branch() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    screen.live[0].talk.head.id = "a".into();
    let _ = screen.hear(vec![News::Branch("a".into(), "main".into())]);
    assert_eq!(screen.talk().head.branch, "main");
}

#[test]
fn a_thread_has_one_line_in_the_list() {
    let mut screen = screen();
    for (id, title) in [("a", "One"), ("b", "Two"), ("a", "New")] {
        screen.enlist(Stage::head(id, title, 60));
    }
    let titles: Vec<&str> = screen.heads.iter().map(|h| &*h.title).collect();
    assert_eq!(titles, ["New", "Two"]);
}

#[test]
fn what_is_cut_off_above_takes_its_clicks_along() {
    let mut list = Part::new(9);
    for (n, row) in ["a", "b", "c", "d"].iter().enumerate() {
        list.click(row, frame::Click::Entry(n));
    }
    let mut part = Part::new(9);
    part.line("");
    part.add_from(list, 2);
    let rows: Vec<usize> = part.clicks.iter().map(|click| click.0).collect();
    assert_eq!(
        (rows, plain(&part)),
        (vec![1, 2], ["", "c", "d"].map(String::from).into())
    );
}

#[test]
fn a_new_thread_greets_in_the_middle() {
    let picture = text(&Stage::new("").open(70, 41));
    let greeting = "What should we build in harbor?";
    let mut rows = picture.lines().enumerate();
    let (y, line) = rows.find(|(_, line)| line.contains(greeting)).unwrap();
    assert!((14..=20).contains(&y), "{y}\n{picture}");
    assert_eq!(line.find(greeting), Some((70 - greeting.len()) / 2));
}

#[test]
fn a_hint_is_shown_where_it_just_fits() {
    let screen = screen();
    for (columns, shown) in [(12, ""), (13, " enter send")] {
        let mut part = Part::new(columns);
        frame::footer(&screen, 0, &mut part);
        assert_eq!(plain(&part), [shown]);
    }
}

#[test]
fn the_panel_leaves_out_what_is_not_known() {
    let mut screen = screen();
    let said = |screen: &Screen| plain(&frame::panel_part(screen, 30)).concat();
    screen.live[0].talk.context = Some((5, 0));
    let nothing = said(&screen);
    assert!(!nothing.contains("Context") && !nothing.contains("Active"));
    screen.live[0].talk.context = Some((5, 1000));
    screen.live[0].talk.head.updated = 1;
    let all = said(&screen);
    assert!(all.contains("Context") && all.contains("Active"), "{all}");
}

#[test]
fn threads_stand_apart_only_in_a_high_window() {
    let mut screen = screen();
    screen.heads = ["a", "b"].map(|id| Stage::head(id, "Same", 60)).into();
    let rows = |rows| {
        let lines = plain(&screen.sidebar_part(30, rows));
        let at = |l: &(usize, &String)| l.1.contains("Same").then_some(l.0);
        let at: Vec<usize> = lines.iter().enumerate().filter_map(|l| at(&l)).collect();
        at[1] - at[0]
    };
    assert_eq!([rows(23), rows(24)], [1, 4]);
}
