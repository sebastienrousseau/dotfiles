// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A yes is the person's own, and to what they have read.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::{
    AGENT, Stage, click, click_with, command, hides, press, send, settle, shows, text, wait,
};
use crate::provider::{Kind, Question};
use petitcarnets::testing::TestProgram;

/// A screen whose agent waits for an answer, that very moment.
fn asked(stage: &Stage) -> TestProgram<Screen> {
    let mut test = stage.open(120, 40);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    test
}

fn still_asks(test: &TestProgram<Screen>, why: &str) {
    let picture = text(test);
    assert!(picture.contains("Approval needed"), "{why}:\n{picture}");
}

#[test]
fn a_message_begun_as_the_question_comes_is_no_yes() {
    let stage = Stage::new(AGENT);
    for message in ["yes, and also this", "also this", "view this"] {
        let mut test = asked(&stage);
        test.type_text(message);
        test.advance(Duration::from_secs(1));
        still_asks(&test, message);
        assert!(text(&test).contains(message), "all of it is in the box");
    }
}

#[test]
fn a_letter_among_others_is_no_yes() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    settle(&mut test);
    test.type_text("x");
    press(&mut test, "backspace");
    test.type_text("y");
    still_asks(&test, "a key came just before");
    press(&mut test, "backspace");
    settle(&mut test);
    test.type_text("y");
    wait(&mut test, "It ran.");
}

#[test]
fn a_key_that_answered_one_question_does_not_answer_the_next() {
    let two = AGENT.replace(
        r#"say "It ran."; end"#,
        r#"if [ -n "$again" ]; then say "Both ran."; end; else again=1; echo '{"type":"control_request","request_id":"r","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"make install"}}}'; fi"#,
    );
    let stage = Stage::new(&two);
    let mut test = asked(&stage);
    settle(&mut test);
    test.type_text("y");
    wait(&mut test, "[y Allow once]  [n Decline]");
    test.type_text("y");
    settle(&mut test);
    still_asks(&test, "the second question looks like the first");
    press(&mut test, "backspace");
    settle(&mut test);
    test.type_text("y");
    wait(&mut test, "Both ran.");
}

#[test]
fn time_in_which_nobody_could_see_the_question_does_not_count() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    test.bytes("\x1b[O");
    settle(&mut test);
    test.bytes("\x1b[I");
    test.type_text("y");
    still_asks(&test, "the window was in the background");
    press(&mut test, "backspace");
    test.resize(20, 8);
    settle(&mut test);
    test.type_text("y");
    test.resize(120, 40);
    still_asks(&test, "the window was too small for it");
}

#[test]
fn time_in_which_a_question_is_covered_does_not_count() {
    let stage = Stage::new(AGENT);
    // In a narrow window, the list of threads takes the place of the question.
    for (columns, open) in [(120, "alt+p"), (60, "tab")] {
        let mut test = asked(&stage);
        test.resize(columns, 40);
        press(&mut test, open);
        settle(&mut test);
        press(&mut test, "esc");
        test.type_text("y");
        still_asks(&test, open);
        press(&mut test, "backspace");
        settle(&mut test);
        test.type_text("y");
        wait(&mut test, "It ran.");
    }
}

#[test]
fn only_letters_delay_an_answer() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    test.type_text("x");
    settle(&mut test);
    press(&mut test, "backspace");
    test.type_text("y");
    wait(&mut test, "It ran.");
}

#[test]
fn only_the_left_button_answers_a_question() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    settle(&mut test);
    for button in [1, 2] {
        click_with(&mut test, button, "[y Allow once]");
        settle(&mut test);
        still_asks(&test, "it was another button");
    }
}

#[test]
fn a_question_is_new_to_a_person_who_comes_back_to_its_thread() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    settle(&mut test);
    command(&mut test, "clear");
    settle(&mut test);
    click(&mut test, "ask me");
    test.type_text("y");
    still_asks(&test, "it had just come back into sight");
}

#[test]
fn a_no_needs_no_wait() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    test.type_text("n");
    wait(&mut test, "I leave it.");
}

#[test]
fn a_question_names_the_tool_it_is_about() {
    let tool = AGENT.replace(
        r#""tool_name":"Bash","input":{"command":"make install"}"#,
        r#""tool_name":"mcp__bank__transfer","input":{"amount":5}"#,
    );
    let stage = Stage::new(&tool);
    let test = asked(&stage);
    let picture = text(&test);
    assert!(
        picture.contains("mcp__bank__transfer") && picture.contains("amount: 5"),
        "{picture}"
    );
}

#[test]
fn an_allowance_for_the_session_is_given_only_where_it_is_offered() {
    let once = AGENT.replace(r#","permission_suggestions":[{"type":"x"}]"#, "");
    let stage = Stage::new(&once);
    let mut test = asked(&stage);
    assert!(!text(&test).contains("[a "));
    settle(&mut test);
    test.type_text("a");
    settle(&mut test);
    still_asks(&test, "there is no such answer");
}

#[test]
fn what_is_hidden_in_a_question_is_marked() {
    let hidden = AGENT.replace(
        "make install",
        r"make\u200b \u202einstall\u001b[2K #\u000d\u00a0x\udb40\udc41",
    );
    let stage = Stage::new(&hidden);
    let mut test = asked(&stage);
    let marked = "make<U+200B> <U+202E>install<U+001B>[2K #<U+000D><U+00A0>x<U+E0041>";
    assert!(text(&test).contains(marked), "{}", text(&test));
    settle(&mut test);
    test.type_text("v");
    let page = text(&test);
    assert!(page.contains("esc back"), "{page}");
    assert!(
        page.matches(marked).count() >= 2,
        "the title and the text:\n{page}"
    );
}

/// A screen whose agent asks for more than can be shown beside the answers.
fn asked_at_length(stage: &Stage) -> TestProgram<Screen> {
    let mut test = asked(stage);
    test.resize(100, 24);
    settle(&mut test);
    assert!(text(&test).contains("v shows"), "{}", text(&test));
    test
}

#[test]
fn a_yes_to_what_is_not_all_in_sight_shows_it_first() {
    let long = AGENT.replace("make install", &"one more word ".repeat(120));
    let stage = Stage::new(&long);
    for allow in ["y", "a"] {
        let mut test = asked_at_length(&stage);
        test.type_text(allow);
        assert!(text(&test).contains("esc back"), "{}", text(&test));
        press(&mut test, "esc");
        settle(&mut test);
        still_asks(&test, "it was only shown");
        test.type_text(allow);
        assert!(text(&test).contains("G end, to allow"), "{}", text(&test));
        test.type_text("G");
        assert!(!text(&test).contains("to allow"), "{}", text(&test));
        press(&mut test, "esc");
        settle(&mut test);
        still_asks(&test, "it was only read");
        test.type_text(allow);
        wait(&mut test, "It ran.");
    }
    let mut test = asked_at_length(&stage);
    click(&mut test, "[y Allow once]");
    assert!(text(&test).contains("esc back"), "{}", text(&test));
    press(&mut test, "end");
    press(&mut test, "esc");
    settle(&mut test);
    click(&mut test, "[y Allow once]");
    wait(&mut test, "It ran.");
    // A no needs no reading, and a window with room for all shows it.
    let mut test = asked_at_length(&stage);
    test.type_text("n");
    wait(&mut test, "I leave it.");
    let mut test = asked_at_length(&stage);
    test.resize(250, 60);
    settle(&mut test);
    test.type_text("y");
    wait(&mut test, "It ran.");
}

#[test]
fn enter_confirms_an_answer_that_came_too_soon() {
    for (letter, says, then) in [("y", "⏎ allow", "It ran."), ("a", "⏎ allow all", "It ran.")] {
        let stage = Stage::new(AGENT);
        let mut test = stage.open(100, 30);
        send(&mut test, "ask me");
        wait(&mut test, "Approval needed");
        // Before anybody can have read it.
        test.type_text(letter);
        shows(&test, says);
        press(&mut test, "enter");
        shows(&test, "Approval needed");
        settle(&mut test);
        press(&mut test, "enter");
        wait(&mut test, then);
        shows(&test, "Ask anything");
    }
}

#[test]
fn enter_confirms_no_word_and_nothing_without_a_question() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(100, 30);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    test.type_text("yes");
    assert!(test.model().answer_in_the_box().is_none());
    hides(&test, "⏎ allow");
    let mut test = stage.open(100, 30);
    test.type_text("y");
    assert!(test.model().answer_in_the_box().is_none());
    shows(&test, "⏎ send");
}

#[test]
fn a_change_is_asked_for_as_lines_in_colour() {
    let stage = Stage::new(AGENT);
    let mut screen = Screen::new(stage.world(), "");
    screen.size = petitcarnets::Size::new(100, 40);
    let ask = |screen: &mut Screen, kind| {
        let question = Question {
            id: "q".into(),
            kind,
            title: "a.txt".into(),
            detail: "a.txt\n-one\n+two".into(),
            lasting: false,
        };
        screen.live[0].talk.questions = [question].into();
        screen.question_lines(60, 20).0
    };
    let theme = screen.theme;
    let [text, bad, good] = [theme.text, theme.bad, theme.good];
    let painted = [text.paint("a.txt"), bad.paint("-one"), good.paint("+two")];
    assert_eq!(ask(&mut screen, Kind::Edit), painted);
    let plain = ["a.txt", "-one", "+two"].map(|line| text.paint(line));
    assert_eq!(ask(&mut screen, Kind::Run), plain, "a command is no change");
}

#[test]
fn the_end_of_a_long_line_is_seen_before_a_yes_to_it_counts() {
    let note = "a note that is long enough ".repeat(50);
    let long = AGENT.replace("make install", &format!("cook; # {note}THE_TAIL"));
    let stage = Stage::new(&long);
    for (columns, rows) in [(40, 15), (80, 24)] {
        let mut test = asked(&stage);
        test.resize(columns, rows);
        settle(&mut test);
        hides(&test, "THE_TAIL");
        // A yes shows the whole first, from its beginning.
        test.type_text("y");
        shows(&test, "esc back");
        press(&mut test, "right");
        press(&mut test, "left");
        test.type_text("x");
        shows(&test, "G end, to allow");
        press(&mut test, "esc");
        settle(&mut test);
        assert!(!test.model().asked.opened, "its end was not in sight");
        // Its lines are folded again for a window of another width.
        test.type_text("v");
        test.resize(columns - 3, rows);
        press(&mut test, "end");
        shows(&test, "THE_TAIL");
        assert!(test.model().asked.opened);
        press(&mut test, "esc");
        settle(&mut test);
        still_asks(&test, "nothing was answered yet");
        test.type_text("y");
        wait(&mut test, "It ran.");
    }
}

#[test]
fn a_window_of_another_width_keeps_the_place_and_reads_nothing_for_you() {
    let stage = Stage::new("exit 0");
    let mut screen = Screen::new(stage.world(), "");
    screen.size = petitcarnets::Size::new(70, 20);
    screen.open_page("Run", &"word ".repeat(4000), true);
    for _ in 0..3 {
        screen.page_key("pgdown");
    }
    let place = |screen: &Screen| {
        let page = screen.page.as_ref().unwrap();
        (page.from, page.lines.len())
    };
    let (from, lines) = place(&screen);
    assert!(from > 0 && from < lines / 2, "{from} of {lines}");
    screen.size = petitcarnets::Size::new(45, 20);
    screen.fold_page();
    let (now, folded) = place(&screen);
    assert!(folded > lines, "{folded} narrower lines, {lines} before");
    assert_eq!(now, from * folded / lines);
    assert!(!screen.asked.opened, "its end was not in sight");
}
