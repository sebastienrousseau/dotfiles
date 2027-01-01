// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Text of others: what it says is shown, and none of it acts.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::{AGENT, Stage, command, press, send, settle, text, wait};
use crate::changes::File;
use crate::provider::{Kind, Progress, Tool};
use crate::threads::Item;
use petitcarnets::Model as _;
use petitcarnets::testing::TestProgram;
use std::fs;

/// A title, the clipboard, a clear, hidden text, marks that turn the text, and
/// the same in one byte each.
const EVIL: &str = "a\x1b]0;evil\x07\x1b]52;c;ZXZpbA==\x07\x1b[2J\x1b[8mb\u{202e}c\u{2066}d\
\u{9b}2Je\u{9d}0;evil\u{9c}\r\x08\x7f\x00\nz";

/// `frame` without its colours, bold and the like.
fn without_styles(frame: &str) -> String {
    let mut parts = frame.split("\x1b[");
    let mut out = parts.next().unwrap_or_default().to_owned();
    for part in parts {
        let rest = part.trim_start_matches(|c: char| c.is_ascii_digit() || c == ';');
        match rest.strip_prefix('m') {
            Some(rest) => out.push_str(rest),
            None => out.extend(["\x1b[", part]),
        }
    }
    out
}

/// Nothing that the frame holds may act, but for the program's own styles.
fn is_harmless(test: &TestProgram<Screen>, at: &str) {
    let view = test.model().view();
    let frame = without_styles(&view.content);
    assert!(!view.content.contains("\x1b[8m"), "{at}: it hides text");
    for shown in [&frame, &view.window_title] {
        let acts = |c: &char| {
            let is_mark = matches!(c, '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}');
            is_mark || (c.is_control() && *c != '\n')
        };
        let found: Vec<char> = shown.chars().filter(acts).collect();
        assert!(found.is_empty(), "{at}: {found:?} in\n{shown:?}");
    }
    assert!(!view.window_title.contains('\n'), "{at}");
    let rows = usize::from(test.model().size.height);
    assert_eq!(
        frame.split('\n').count(),
        rows,
        "{at}: a name has two lines"
    );
    assert_eq!(
        test.screen().osc_log().iter().find(|o| o.starts_with("52")),
        None
    );
}

/// A thread that somebody else wrote.
fn write_thread(stage: &Stage) {
    let store = stage.world().store;
    let mut head = Stage::head("t1", EVIL, 5);
    head.folder = format!("/w/{EVIL}");
    head.branch = EVIL.into();
    head.model = EVIL.into();
    head.session = EVIL.into();
    store.save(&head).unwrap();
    let tool = |kind| {
        Item::Tool(Tool {
            id: EVIL.into(),
            kind,
            title: EVIL.into(),
            output: format!("{EVIL}\n{EVIL}"),
            progress: Progress::Failed,
        })
    };
    let marked = format!(
        "# {EVIL}\n- `{EVIL}`\n\n```{EVIL}\n{EVIL}\n```\n|{EVIL}|b|\n|-|-|\n|{EVIL}|d|\n[{EVIL}]({EVIL})"
    );
    let file = File {
        path: EVIL.into(),
        added: 1,
        removed: 1,
    };
    let items = [
        Item::User(EVIL.into()),
        Item::Thought(EVIL.into()),
        tool(Kind::Run),
        tool(Kind::Edit),
        Item::Agent(marked),
        Item::Changes(EVIL.into(), EVIL.into(), vec![file]),
        Item::Note(EVIL.into()),
        Item::Worked(3),
    ];
    store.append("t1", &items).unwrap();
}

#[test]
fn a_thread_of_somebody_else_does_not_act_on_the_terminal() {
    let stage = Stage::new(AGENT);
    write_thread(&stage);
    for (columns, rows) in [(170, 60), (60, 60)] {
        let mut world = stage.world();
        world.skills.push(EVIL.into());
        world.agents[0].title = EVIL.into();
        let screen = Screen::new(world, "");
        let link = screen.link();
        let mut test = TestProgram::new(screen, columns, rows);
        Screen::wake_with(&link, test.sender());
        is_harmless(&test, "the start");
        press(&mut test, "alt+down");
        wait(&mut test, "Worked");
        is_harmless(&test, "the thread");
        press(&mut test, "ctrl+o");
        is_harmless(&test, "its work, open");
        for menu in ["ctrl+r", "alt+p", "ctrl+t"] {
            press(&mut test, menu);
            is_harmless(&test, menu);
            press(&mut test, "esc");
        }
        test.type_text("$a");
        is_harmless(&test, "the skills");
        press(&mut test, "enter");
        is_harmless(&test, "a skill in the box");
    }
}

#[test]
fn a_paste_does_not_act_on_the_terminal() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    test.bytes("\x1b[200~one\x1b]0;evil\x07\u{202e}two\u{9b}2J\x08\x1b[201~");
    is_harmless(&test, "a paste");
    assert!(text(&test).contains("two"));
}

/// [`EVIL`] in JSON, and safe in the quotes of a shell.
fn json() -> String {
    let code = |c: char| match c {
        'a'..='z' | 'A'..='Z' | '0'..='9' => c.to_string(),
        c => format!("\\u{:04x}", u32::from(c)),
    };
    EVIL.chars().map(code).collect()
}

#[test]
fn an_agent_does_not_act_on_the_terminal() {
    let evil = json();
    let script = format!(
        r#"while read -r line; do case "$line" in
*initialize*) printf '%s\n' '{{"type":"control_response","response":{{"response":{{"models":[{{"value":"{evil}","displayName":"{evil}"}}]}}}}}}' ;;
*control_response*) printf '%s\n' '{{"type":"result","subtype":"error","result":"{evil}","errors":["{evil}"]}}' ;;
*'"user"'*) printf '%s\n' '{{"type":"system","subtype":"init","session_id":"{evil}","model":"{evil}"}}' \
'{{"type":"stream_event","event":{{"delta":{{"type":"text_delta","text":"{evil}"}}}}}}' \
'{{"type":"control_request","request_id":"{evil}","request":{{"subtype":"can_use_tool","tool_name":"{evil}","input":{{"command":"{evil}","{evil}":"{evil}"}}}}}}' ;;
esac; done"#
    );
    let stage = Stage::new(&script);
    let mut test = stage.open(170, 50);
    send(&mut test, "go");
    wait(&mut test, "Approval needed");
    is_harmless(&test, "the question");
    settle(&mut test);
    test.type_text("v");
    is_harmless(&test, "all of the question");
    press(&mut test, "esc");
    command(&mut test, "ai");
    is_harmless(&test, "the models");
    press(&mut test, "esc");
    settle(&mut test);
    test.type_text("n");
    wait(&mut test, "Failed");
    is_harmless(&test, "the failure");
}

#[test]
fn the_last_words_of_an_agent_do_not_act_on_the_terminal() {
    let stage =
        Stage::new(r"read -r _; printf '\033]0;evil\007\033[2Jgone\302\2332J\n' >&2; exit 1");
    let mut test = stage.open(120, 40);
    send(&mut test, "go");
    wait(&mut test, "gone");
    is_harmless(&test, "its last words");
}

#[test]
fn a_file_s_name_does_not_act_on_the_terminal() {
    let stage = Stage::new(AGENT);
    super::stage::git(&stage);
    let name = EVIL.replace(['\0', '/'], "");
    fs::write(
        stage.folder.path.join("harbor").join(format!("Q{name}")),
        "",
    )
    .unwrap();
    let mut test = stage.open(120, 40);
    test.type_text("@Q");
    wait(&mut test, "evil");
    is_harmless(&test, "the files");
    press(&mut test, "enter");
    is_harmless(&test, "a file in the box");
}
