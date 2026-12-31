// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! An agent is stopped once its thread has used what it may.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::*;
use crate::limit::Amounts;
use crate::threads::Item;
use petitcarnets::testing::TestProgram;
use std::sync::atomic::{AtomicU64, Ordering};

/// An agent that never ends by itself: each call of the model costs $0.40;
/// `once` is one of them. It waits while there is a file `dot.hold`. `deaf`: it does not listen to the stop.
const SPENDER: &str = r#"
end() { printf '{"type":"result","subtype":"success"}\n'; }
call() {
  printf '{"type":"assistant","message":{"id":"m%s","model":"claude-opus-5-6","usage":{"output_tokens":20000},"content":[{"type":"tool_use","id":"t%s","name":"Bash","input":{"command":"make"}}]}}\n' "$n" "$n"
}
work() {
  n=0; while [ -f "$0.hold" ]; do sleep 0.01; done
  while [ "$n" -lt 40 ]; do n=$((n + 1)); call; [ -z "$slow" ] || break; sleep 0.05; done
}
while read -r line; do
  case "$line" in
    *initialize*) ;;
    *interrupt*) [ -n "$deaf" ] || { kill "$work"; wait; work=; end; } ;;
    *'"user"'*once*) n=1; call; end ;;
    *'"user"'*deaf*) deaf=yes; slow=yes; work ;;
    *'"user"'*) [ -n "$work" ] || { work & work=$!; } ;;
  esac
done
"#;

/// The screen with a clock of the test's own.
fn open_at(stage: &Stage, now: fn() -> u64) -> TestProgram<Screen> {
    let mut world = stage.world();
    world.now = now;
    let screen = Screen::new(world, "");
    let link = screen.link();
    let test = TestProgram::new(screen, 160, 40);
    Screen::wake_with(&link, test.sender());
    test
}

fn limit_of(test: &TestProgram<Screen>) -> (Amounts, Amounts) {
    let head = &test.model().talk().head;
    (head.limit, head.used)
}

#[test]
fn money_stops_the_agent_at_work_and_nothing_goes_on_after_it() {
    let stage = Stage::new(SPENDER);
    let mut test = stage.open(160, 40);
    command(&mut test, "limit $1");
    shows(&test, "Limit: $0.00 of $1.00.");
    send(&mut test, "go");
    send(&mut test, "and then this");
    finish(&mut test);
    let used = limit_of(&test).1;
    // Some calls after the one that reached it may have been under way, more
    // on a busy computer; nobody stops it, and it makes 40.
    assert!((1_200_000..16_000_000).contains(&used.money), "{used:?}");
    let screen = test.model();
    let says = |i: &Item| *i == Item::Note("The limit of $1.00 is reached.".into());
    assert_eq!(screen.talk().items.iter().filter(|i| says(i)).count(), 1);
    shows(&test, "The limit of $1.00 is reached.");
    // Nothing more begins, now or after a restart.
    press(&mut test, "ctrl+c");
    send(&mut test, "more");
    shows(&test, "The limit of $1.00 is reached. /limit sets another.");
    assert_eq!(test.model().composer.value(), "more", "it is not lost");
    let mut test = stage.open(160, 40);
    press(&mut test, "left");
    press(&mut test, "enter");
    send(&mut test, "more");
    shows(&test, "The limit of $1.00 is reached. /limit sets another.");
    press(&mut test, "ctrl+c");
    command(&mut test, "limit off");
    send(&mut test, "once");
    finish(&mut test);
    assert_eq!(limit_of(&test).1.money, 400_000);
    wait(&mut test, "about $0.40");
}

#[test]
fn steps_stop_it_too_and_the_list_says_why() {
    let stage = Stage::new(SPENDER);
    let mut test = stage.open(160, 40);
    command(&mut test, "limit 3 steps");
    // It begins when nobody looks.
    let hold = stage.folder.path.join("dot.hold");
    std::fs::write(&hold, "").unwrap();
    send(&mut test, "go");
    command(&mut test, "clear");
    std::fs::remove_file(&hold).unwrap();
    finish(&mut test);
    let live = &test.model().live[0];
    // How many more it took while it was told to stop is a matter of the
    // computer's load; by itself it takes 40.
    assert!((3..40).contains(&live.talk.head.used.steps));
    let reason = test.model().reason(&live.talk.head);
    assert_eq!(reason.as_deref(), Some("The limit of 3 steps is reached."));
    assert_eq!(test.model().place(&live.talk.head), "Needs you");
}

#[test]
fn an_agent_that_does_not_listen_is_ended() {
    static NOW: AtomicU64 = AtomicU64::new(1_000_000);
    let stage = Stage::new(SPENDER);
    let mut test = open_at(&stage, || NOW.load(Ordering::Relaxed));
    command(&mut test, "limit 30m");
    send(&mut test, "deaf");
    wait(&mut test, "make");
    NOW.fetch_add(1799, Ordering::Relaxed);
    settle(&mut test);
    assert!(test.model().talk().is_busy());
    shows(&test, "29m59s of 30m");
    NOW.fetch_add(1, Ordering::Relaxed);
    settle(&mut test);
    shows(&test, "The limit of 30m is reached.");
    assert!(test.model().talk().is_busy(), "it is asked to stop");
    NOW.fetch_add(2, Ordering::Relaxed);
    finish(&mut test);
    assert!(test.model().live[0].process.is_none(), "and then made to");
    assert_eq!(limit_of(&test).1.seconds, 1802);
}

#[test]
fn a_person_does_not_wait_for_an_agent_that_does_not_listen() {
    static NOW: AtomicU64 = AtomicU64::new(1_000_000);
    let stage = Stage::new(SPENDER);
    let mut test = open_at(&stage, || NOW.load(Ordering::Relaxed));
    send(&mut test, "deaf");
    wait(&mut test, "make");
    press(&mut test, "esc");
    NOW.fetch_add(1, Ordering::Relaxed);
    settle(&mut test);
    assert!(test.model().talk().is_busy(), "it has a moment to stop");
    // Asking again does not begin the wait anew.
    press(&mut test, "esc");
    NOW.fetch_add(1, Ordering::Relaxed);
    finish(&mut test);
    shows(&test, "Stopped");
    assert!(test.model().live[0].process.is_none(), "it is made to");
    // It goes on as before, and the next turn has its own time.
    send(&mut test, "deaf");
    wait(&mut test, "Working for 0s");
    NOW.fetch_add(60, Ordering::Relaxed);
    settle(&mut test);
    assert!(test.model().talk().is_busy());
}

#[test]
fn the_time_the_person_takes_to_answer_is_theirs() {
    static NOW: AtomicU64 = AtomicU64::new(1_000_000);
    let stage = Stage::new(AGENT);
    let mut test = open_at(&stage, || NOW.load(Ordering::Relaxed));
    command(&mut test, "limit 1m");
    send(&mut test, "ask");
    wait(&mut test, "make install");
    NOW.fetch_add(3600, Ordering::Relaxed);
    settle(&mut test);
    test.type_text("y");
    finish(&mut test);
    assert_eq!(limit_of(&test).1.seconds, 0);
}

#[test]
fn a_limit_is_chosen_from_a_menu_which_says_what_was_used() {
    let stage = Stage::new(SPENDER);
    let mut test = stage.open(160, 40);
    command(&mut test, "limit");
    shows(&test, "Stop the agent after, from now");
    press(&mut test, "down");
    press(&mut test, "enter");
    assert_eq!(limit_of(&test).0.money, 5_000_000);
    command(&mut test, "budget");
    shows(&test, "Limit: $0.00 of $5.00");
    press(&mut test, "enter");
    shows(&test, "No limit.");
    command(&mut test, "limit 5 apples");
    shows(&test, "Write a limit as $5, 30m or 50 steps");
    command(&mut test, "limit");
    for _ in 0..4 {
        press(&mut test, "down");
    }
    press(&mut test, "enter");
    assert_eq!(test.model().composer.value(), "/limit ");
}

#[test]
fn money_is_not_promised_where_the_cost_is_not_known() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(160, 40);
    command(&mut test, "limit $5");
    command(&mut test, "ai aider");
    send(&mut test, "hello");
    finish(&mut test);
    send(&mut test, "again");
    shows(&test, "the limit of money cannot be kept");
    press(&mut test, "ctrl+c");
    command(&mut test, "limit $1");
    shows(&test, "What this agent costs is not known here.");
    command(&mut test, "limit 5 steps");
    shows(&test, "This agent does not tell its steps.");
    command(&mut test, "limit 1h");
    send(&mut test, "again");
    finish(&mut test);
    assert!(
        test.model()
            .talk()
            .items
            .contains(&Item::User("again".into()))
    );
}

#[test]
fn steps_are_not_promised_where_they_are_not_told() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(160, 40);
    command(&mut test, "limit 5 steps");
    command(&mut test, "ai aider");
    send(&mut test, "hello");
    shows(
        &test,
        "does not tell its steps, so their limit cannot be kept.",
    );
}

#[test]
fn a_limit_set_while_it_works_counts_from_then() {
    static NOW: AtomicU64 = AtomicU64::new(1_000_000);
    let stage = Stage::new(AGENT);
    let mut test = open_at(&stage, || NOW.load(Ordering::Relaxed));
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    NOW.fetch_add(100, Ordering::Relaxed);
    command(&mut test, "limit 1m");
    settle(&mut test);
    assert!(test.model().talk().is_busy());
}

#[test]
fn nothing_is_shortened_over_the_limit() {
    let stage = Stage::new(SPENDER);
    let mut test = stage.open(160, 40);
    command(&mut test, "limit 1 step");
    send(&mut test, "once");
    finish(&mut test);
    command(&mut test, "compact");
    shows(&test, "The limit of 1 step is reached.");
}

#[test]
fn a_tool_that_waits_for_the_person_says_so() {
    static NOW: AtomicU64 = AtomicU64::new(1000);
    let waits = "case $4 in hello) echo ready ;; *) \
        printf '\\033[1mTo log in, visit:\\nhttps://example.org/in\\n' >&2; sleep 60 ;; esac";
    let stage = Stage::new(waits);
    let mut test = open_at(&stage, || NOW.load(Ordering::Relaxed));
    command(&mut test, "ai aider");
    // What answers is not talked over.
    send(&mut test, "hello");
    wait(&mut test, "ready");
    finish(&mut test);
    send(&mut test, "wait");
    for _ in 0..50 {
        std::thread::sleep(Duration::from_millis(10));
        test.advance(Duration::from_millis(100));
    }
    hides(&test, "log in");
    NOW.store(1006, Ordering::Relaxed);
    wait(&mut test, "To log in, visit:");
    shows(&test, "https://example.org/in");
    press(&mut test, "esc");
    wait(&mut test, "Stopped");
}
