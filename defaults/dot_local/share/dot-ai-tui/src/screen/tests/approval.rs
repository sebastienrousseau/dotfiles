// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A yes is the person's own, and to what they have read.

use super::super::*;
use super::stage::{AGENT, Stage, click, press, send, settle, text, wait};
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
fn a_question_is_new_to_a_person_who_comes_back_to_its_thread() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    settle(&mut test);
    press(&mut test, "ctrl+n");
    settle(&mut test);
    click(&mut test, "ask me");
    test.type_text("y");
    still_asks(&test, "it had just come back into sight");
}

#[test]
fn a_no_and_a_click_need_no_wait() {
    let stage = Stage::new(AGENT);
    let mut test = asked(&stage);
    test.type_text("n");
    wait(&mut test, "I leave it.");
    let mut test = asked(&stage);
    click(&mut test, "[y Allow once]");
    wait(&mut test, "It ran.");
}

#[test]
fn a_question_names_the_tool_it_is_about() {
    let tool = AGENT.replace(
        r#""tool_name":"Bash","input":{"command":"make install"}"#,
        r#""tool_name":"mcp__bank__transfer","input":{"amount":5}"#,
    );
    let test = asked(&Stage::new(&tool));
    let picture = text(&test);
    assert!(
        picture.contains("mcp__bank__transfer") && picture.contains("amount: 5"),
        "{picture}"
    );
}

#[test]
fn an_allowance_for_the_session_is_given_only_where_it_is_offered() {
    let once = AGENT.replace(r#","permission_suggestions":[{"type":"x"}]"#, "");
    let mut test = asked(&Stage::new(&once));
    assert!(!text(&test).contains("[a "));
    settle(&mut test);
    test.type_text("a");
    settle(&mut test);
    still_asks(&test, "there is no such answer");
}
