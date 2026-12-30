// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The agents on a phone.

use super::super::*;
use super::stage::*;
use petitcarnets::testing::TestProgram;
use std::fs;

/// Is `dot` with its agent, and the tmux it stays in: one session at most.
fn script() -> String {
    let tmux = r#"
case "$1" in
  has-session) [ -f "$0.away" ]; exit ;;
  new-session) printf '%s\n' "$*" >"$0.away"; exit ;;
  kill-session) rm "$0.away"; exit ;;
  capture-pane) echo "Remote Control is on"; exit ;;
esac
"#;
    format!("{tmux}{AGENT}")
}

fn staying(stage: &Stage) -> TestProgram<Screen> {
    let mut world = stage.world();
    world.stays_in = Some(world.program.clone());
    let screen = Screen::new(world, "");
    let link = screen.link();
    let test = TestProgram::new(screen, 120, 40);
    Screen::wake_with(&link, test.sender());
    test
}

#[test]
fn the_way_over_ssh_is_a_page() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 40);
    command(&mut test, "phone");
    shows(&test, "On your phone");
    hides(&test, "own app");
    press(&mut test, "enter");
    wait(&mut test, "On the phone, in an app for SSH");
}

#[test]
fn a_thread_goes_to_its_ais_own_app_and_comes_back() {
    let stage = Stage::new(&script());
    let away = stage.folder.path.join("dot.away");
    let mut test = staying(&stage);
    send(&mut test, "hello");
    finish(&mut test);
    command(&mut test, "rc");
    press(&mut test, "down");
    shows(&test, "This thread, in Claude Code's own app");
    press(&mut test, "enter");
    wait(&mut test, "Remote Control is on");
    let words = fs::read_to_string(&away).unwrap();
    assert!(
        words.contains("ai start claude --resume s1 --remote-control"),
        "{words}"
    );
    press(&mut test, "esc");
    // Two on one session would each go their own way.
    send(&mut test, "more");
    shows(&test, "This thread is open in its AI's own app.");
    assert_eq!(test.model().composer.value(), "more");
    press(&mut test, "ctrl+c");
    command(&mut test, "phone");
    press(&mut test, "down");
    press(&mut test, "enter");
    shows(&test, "The thread is here again.");
    assert!(!away.exists());
    send(&mut test, "more");
    finish(&mut test);
    assert_eq!(test.model().composer.value(), "");
}

#[test]
fn a_thread_at_work_stays_where_it_is() {
    let stage = Stage::new(&script());
    let mut test = staying(&stage);
    send(&mut test, "hello");
    finish(&mut test);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    command(&mut test, "phone");
    press(&mut test, "down");
    press(&mut test, "enter");
    shows(&test, "The agent works: stop it first, or wait.");
}

#[test]
fn an_app_that_does_not_open_says_why() {
    let no =
        r#"case "$1" in new-session) echo "no room" >&2; exit 1 ;; has-session) exit 1 ;; esac"#;
    let stage = Stage::new(&format!("{no}\n{AGENT}"));
    let mut test = staying(&stage);
    send(&mut test, "hello");
    finish(&mut test);
    command(&mut test, "phone");
    press(&mut test, "down");
    press(&mut test, "enter");
    wait(&mut test, "It did not open: no room");
}
