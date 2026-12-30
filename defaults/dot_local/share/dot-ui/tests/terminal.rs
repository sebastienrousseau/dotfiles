// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The program as the shell runs it, on a real terminal.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

mod common;

use common::OnTerminal;
use std::process::Command;

/// Prints the status of the command before it, and outlives Ctrl-C to do so.
const SAY_STATUS: &str = "echo status=$?;";

/// What a light terminal answers to the question for its background.
const LIGHT: &str = "\x1b]11;rgb:ffff/ffff/ffff\x1b\\\x1b[?62;22c";

/// The question itself.
const QUESTION: &str = "\x1b]11;?";

#[test]
fn the_built_program_says_its_version() {
    let output = Command::new(env!("CARGO_BIN_EXE_dot-ui"))
        .arg("--version")
        .output()
        .expect("it runs");
    let version = String::from_utf8(output.stdout).expect("text");
    assert_eq!(version, format!("dot-ui {}\n", dot_ui::VERSION));
}

#[test]
fn a_chosen_line_goes_to_the_script() {
    let script = r#"x=$(printf 'one\ntwo\n' | dot-ui pick --header H); echo "got=$x status=$?""#;
    let mut terminal = OnTerminal::start(script, &[]);
    terminal.answer("esc cancel", "tw\r");
    terminal.wait_for("got=two status=0");
    assert!(
        terminal.screen.contains("\x1b[1m"),
        "in colour: {}",
        terminal.screen
    );
}

#[test]
fn a_cancelled_list_gives_the_script_nothing() {
    for key in ["\x03", "\x1b"] {
        let script = r#"x=$(printf 'one\n' | dot-ui pick); echo "got=$x. status=$?""#;
        let mut terminal = OnTerminal::start(script, &[]);
        terminal.answer("esc cancel", key);
        terminal.wait_for("got=. status=1");
    }
}

#[test]
fn a_still_picture_is_no_list() {
    let script = format!("echo a | dot-ui pick; {SAY_STATUS}");
    let mut terminal = OnTerminal::start(&script, &[("DOT_UI_SNAPSHOT", "1")]);
    terminal.wait_for("status=2");
}

#[test]
fn the_steps_are_drawn_live_on_a_terminal() {
    let script = r#"{
        echo '{"t":"step","id":"a","label":"Alpha"}'; sleep 0.3
        echo '{"t":"step","id":"a","state":"ok"}'
        echo '{"t":"done","summary":"all of it"}'
    } | dot-ui run; echo status=$?"#;
    let mut terminal = OnTerminal::start(script, &[]);
    terminal.wait_for("status=0");
    // Which picture comes first depends on how soon the first step is read.
    let turns = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏";
    let seen = turns.chars().filter(|c| terminal.screen.contains(*c));
    assert!(seen.count() > 1, "it turns: {}", terminal.screen);
    for part in ["✓", "all of it"] {
        assert!(
            terminal.screen.contains(part),
            "{part}: {}",
            terminal.screen
        );
    }
}

#[test]
fn ctrl_c_ends_the_live_steps_as_an_interrupt() {
    let script = r#"trap : INT; {
        echo '{"t":"step","id":"a","label":"Alpha"}'; exec sleep 15
    } | dot-ui run; echo status=$?"#;
    let mut terminal = OnTerminal::start(script, &[]);
    terminal.answer("Alpha", "\x03");
    terminal.wait_for("status=130");
    assert!(!terminal.screen.contains("Done"), "{}", terminal.screen);
}

#[test]
fn a_light_terminal_gets_colours_that_read_on_it() {
    let script = format!("echo A | DOT_UI_SNAPSHOT=1 dot-ui run; {SAY_STATUS}");
    let theme = [
        ("TERM", "xterm-kitty"),
        ("DOT_UI_BG", "#1e1e2e"),
        ("DOT_UI_SUCCESS", "#445566"),
    ];
    let mut terminal = OnTerminal::start(&script, &theme);
    terminal.answer(QUESTION, LIGHT);
    terminal.wait_for("status=0");
    let fixed = "38;2;21;112;44mDone";
    assert!(terminal.screen.contains(fixed), "{:?}", terminal.screen);
}

#[test]
fn ctrl_c_stops_the_question_for_the_background() {
    let script = format!("trap : INT; echo A | dot-ui run; {SAY_STATUS}");
    let mut terminal = OnTerminal::start(&script, &[("TERM", "xterm-kitty")]);
    terminal.answer(QUESTION, "\x03");
    terminal.wait_for("status=130");
}

#[test]
fn ctrl_c_is_an_interrupt_also_where_the_signal_is_ignored() {
    let script = format!("trap '' INT; echo A | dot-ui run; {SAY_STATUS}");
    let mut terminal = OnTerminal::start(&script, &[("TERM", "xterm-kitty")]);
    terminal.answer(QUESTION, "\x03");
    terminal.wait_for("status=130");
}

#[test]
fn a_table_asks_the_terminal_nothing() {
    let script = format!("echo A | dot-ui table; {SAY_STATUS}");
    for (border, drawn) in [("", "125;125;146"), ("#010203", "1;2;3")] {
        let theme = [
            ("TERM", "xterm-kitty"),
            ("DOT_UI_BG", "#1e1e2e"),
            ("DOT_UI_BORDER", border),
        ];
        let mut terminal = OnTerminal::start(&script, &theme);
        terminal.wait_for("status=0");
        let screen = &terminal.screen;
        assert!(
            !screen.contains("\x1b]") && !screen.contains("\x1b[c"),
            "{screen:?}"
        );
        assert!(
            screen.contains(&format!("\x1b[38;2;{drawn}m│")),
            "{screen:?}"
        );
    }
}

#[test]
fn a_program_in_the_background_leaves_the_terminal_alone() {
    let script = format!("set -m; {{ echo A | dot-ui run; {SAY_STATUS} }} & wait");
    let mut terminal = OnTerminal::start(&script, &[("TERM", "xterm-kitty")]);
    terminal.wait_for("status=0");
    assert!(
        !terminal.screen.contains("\x1b]11"),
        "{:?}",
        terminal.screen
    );
}

#[test]
fn a_terminal_without_colours_is_not_asked_for_its_background() {
    let script = format!("echo A | dot-ui run; {SAY_STATUS}");
    let plain = [("TERM", "xterm-kitty"), ("NO_COLOR", "1")];
    let mut terminal = OnTerminal::start(&script, &plain);
    terminal.wait_for("status=0");
    assert!(
        !terminal.screen.contains("\x1b]11"),
        "{:?}",
        terminal.screen
    );
}

#[test]
fn a_list_without_a_terminal_of_its_own_cannot_be_shown() {
    // Standard error is a terminal, but not the one this session has. macOS
    // has no `setsid`: there the shell says so, with a status of its own.
    let script = format!("printf 'a\\nb\\n' | setsid -w dot-ui pick; {SAY_STATUS}");
    let mut terminal = OnTerminal::start(&script, &[]);
    terminal.wait_for(if cfg!(target_os = "linux") {
        "status=2"
    } else {
        "status="
    });
}
