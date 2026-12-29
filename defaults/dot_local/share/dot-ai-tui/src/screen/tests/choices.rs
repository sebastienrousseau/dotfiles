// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Choosing: the menus, the panes, and what is written in the box.

use super::super::*;
use super::stage::{AGENT, Stage, click, git, press, send, text, wait};
use petitcarnets::testing::TestProgram;
use std::fs;

fn choose(test: &mut TestProgram<Screen>, name: &str) {
    press(test, "ctrl+k");
    test.type_text(name);
    press(test, "enter");
}

#[test]
fn a_model_is_chosen_from_the_list_or_by_its_name() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "go");
    wait(&mut test, "Done now.");
    press(&mut test, "ctrl+p");
    for part in ["The agent's own choice", "Big 9", "in use"] {
        assert!(text(&test).contains(part), "{part}:\n{}", text(&test));
    }
    press(&mut test, "enter");
    assert!(text(&test).contains("Claude Code · Default model"));
    press(&mut test, "ctrl+p");
    test.type_text("tiny-2x");
    press(&mut test, "backspace");
    assert!(text(&test).contains("Enter uses this name"));
    press(&mut test, "enter");
    assert!(text(&test).contains("Claude Code · tiny-2 "));
    send(&mut test, "go on");
    wait(&mut test, "go on");
    for _ in 0..400 {
        let words = fs::read_to_string(stage.folder.path.join("dot.log")).unwrap();
        if words.contains("--model tiny-2") {
            return;
        }
        std::thread::sleep(Duration::from_millis(10));
        test.advance(Duration::from_millis(1));
    }
    panic!("the agent was not started with the model");
}

#[test]
fn access_is_chosen_from_a_menu_that_says_what_it_means() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    click(&mut test, "Supervised");
    for part in [
        "asks before changes and commands",
        "edits files, asks before the rest",
        "the agent's reviewer decides what to ask",
        "asks nothing; the sandbox still holds it",
    ] {
        assert!(text(&test).contains(part), "{part}:\n{}", text(&test));
    }
    click(&mut test, "Auto-accept edits");
    assert!(text(&test).contains("· Auto-accept edits"));
    press(&mut test, "ctrl+g");
    test.type_text("no such agent");
    assert!(text(&test).contains("Nothing found"));
    press(&mut test, "enter");
    assert!(!text(&test).contains("Nothing found"), "it closes");
    press(&mut test, "ctrl+g");
    press(&mut test, "down");
    press(&mut test, "up");
    press(&mut test, "esc");
    assert!(text(&test).contains("Claude Code · "), "nothing is changed");
}

#[test]
fn nothing_is_changed_under_an_agent_that_works() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    press(&mut test, "shift+tab");
    assert!(text(&test).contains("The agent works: stop it first, or wait."));
    assert!(text(&test).contains("· Supervised"));
    test.type_text("x");
    press(&mut test, "esc");
    wait(&mut test, "Stopped");
}

#[test]
fn the_panes_are_hidden_and_shown_again() {
    let stage = Stage::new("");
    git(&stage);
    let mut test = stage.open(170, 40);
    assert!(text(&test).contains("/ Search") && text(&test).contains("Branch   main"));
    press(&mut test, "ctrl+b");
    assert!(!text(&test).contains("/ Search"));
    press(&mut test, "ctrl+t");
    assert!(!text(&test).contains("Branch   main"));
    choose(&mut test, "find a thread");
    assert!(text(&test).contains("No threads yet"), "it shows them");
    press(&mut test, "esc");
    choose(&mut test, "show or hide the panel");
    assert!(text(&test).contains("Branch   main"));
}

#[test]
fn a_worktree_is_a_new_thread_in_a_folder_of_its_own() {
    let stage = Stage::new("");
    git(&stage);
    let harbor = stage.folder.path.join("harbor");
    let commit = std::process::Command::new("git")
        .arg("-C")
        .arg(&harbor)
        .args(["-c", "user.name=x", "-c", "user.email=x@example.org"])
        .args([
            "-c",
            "commit.gpgsign=false",
            "-c",
            "core.hooksPath=/dev/null",
        ])
        .args(["commit", "-q", "--allow-empty", "-m", "first"])
        .status();
    assert!(commit.unwrap().success());
    let mut test = stage.open(170, 40);
    choose(&mut test, "worktree");
    wait(&mut test, "What should we build in harbor-f4240?");
    assert!(!text(&test).contains("Branch   main"), "{}", text(&test));
    let made = stage.folder.path.join("harbor-f4240");
    assert_eq!(test.model().talk().head.folder, made.to_string_lossy());
}

#[test]
fn a_worktree_that_cannot_be_made_is_said() {
    let stage = Stage::new("");
    git(&stage);
    fs::write(stage.folder.path.join("harbor-f4240"), "in the way").unwrap();
    let mut test = stage.open(120, 40);
    choose(&mut test, "worktree");
    wait(&mut test, "No worktree:");
}

#[test]
fn a_message_has_many_lines_and_the_last_one_comes_back() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    press(&mut test, "enter");
    assert!(text(&test).contains("What should we build"), "none is sent");
    test.type_text("one");
    press(&mut test, "shift+enter");
    test.type_text("two");
    press(&mut test, "enter");
    wait(&mut test, "Done now.");
    let heads = stage.world().store.heads();
    let kept = stage.world().store.items(&heads[0].id);
    assert_eq!(kept[0], crate::threads::Item::User("one\ntwo".into()));
    press(&mut test, "up");
    assert_eq!(test.model().composer.value(), "one\ntwo");
}

#[test]
fn what_waited_comes_back_to_the_box_after_a_stop() {
    let stage = Stage::new("sleep 5");
    let mut test = stage.open(120, 40);
    press(&mut test, "ctrl+g");
    test.type_text("aider");
    press(&mut test, "enter");
    send(&mut test, "first");
    for n in 1..=5 {
        send(&mut test, &format!("later {n}"));
    }
    assert!(text(&test).contains("and 2 more"), "{}", text(&test));
    press(&mut test, "esc");
    wait(&mut test, "Stopped");
    let waited: Vec<String> = (1..=5).map(|n| format!("later {n}")).collect();
    assert_eq!(test.model().composer.value(), waited.join("\n"));
}
