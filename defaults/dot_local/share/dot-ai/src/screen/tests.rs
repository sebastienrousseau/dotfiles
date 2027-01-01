// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The screen as the person has it: keys in, and what the terminal shows.

mod approval;
mod asking;
mod choices;
mod commands;
mod corners;
mod door;
mod every_ai;
mod hostile;
mod keys;
mod limits;
mod pictures;
mod reading;
mod rewind;
mod roster;
mod rows;
mod saving;
mod sizes;
mod stage;

use super::*;
use crate::threads::Item;
use petitcarnets::testing::TestProgram;
use stage::{AGENT, Stage, click, command, git, press, send, settle, text, wait};
use std::fs;

#[test]
fn a_message_gets_its_answer_and_the_thread_is_kept() {
    let stage = Stage::new(AGENT);
    git(&stage);
    let mut test = stage.open(170, 40);
    assert!(text(&test).contains("What should we build in harbor?"));
    send(&mut test, "Fix the bug");
    wait(&mut test, "1 changed file");
    let shown = text(&test);
    for part in [
        "harbor / Fix the bug",
        "Done now.",
        "new.txt",
        "+1 −0",
        "Big 9",
        "Branch   main",
    ] {
        assert!(shown.contains(part), "no {part:?} in:\n{shown}");
    }
    let heads = stage.world().store.heads();
    assert_eq!(
        (
            heads.len(),
            heads[0].title.as_str(),
            heads[0].session.as_str()
        ),
        (1, "Fix the bug", "s1")
    );
    let kept = stage.world().store.items(&heads[0].id);
    assert!(
        matches!(&kept[..], [Item::User(_), Item::Agent(a), Item::Worked(0), Item::Changes(..)] if a == "Done **now**.")
    );
    let words = fs::read_to_string(stage.folder.path.join("dot.log")).unwrap();
    assert!(words.starts_with("ai start claude --print"), "{words}");
}

#[test]
fn a_thread_goes_on_the_next_day() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(100, 30);
    send(&mut test, "Fix the bug");
    wait(&mut test, "Done now.");
    drop(test);
    let mut test = stage.open(100, 30);
    press(&mut test, "tab");
    press(&mut test, "enter");
    assert!(text(&test).contains("Done now."));
    send(&mut test, "And the other");
    wait(&mut test, "And the other");
    for _ in 0..400 {
        if fs::read_to_string(stage.folder.path.join("dot.log"))
            .unwrap()
            .contains("--resume s1")
        {
            return;
        }
        std::thread::sleep(Duration::from_millis(10));
        test.advance(Duration::from_millis(1));
    }
    panic!("the session was not resumed");
}

#[test]
fn a_question_waits_for_a_yes_or_no_that_is_no_letter_of_a_message() {
    let stage = Stage::new(AGENT);
    for (key, answer) in [("y", "It ran."), ("a", "It ran."), ("n", "I leave it.")] {
        let mut test = stage.open(120, 40);
        send(&mut test, "ask me");
        wait(&mut test, "Approval needed: run a command");
        assert!(
            text(&test).contains("command: make install")
                && text(&test).contains("Approval\n") | text(&test).contains("Approval ")
        );
        test.type_text("x");
        test.type_text(key);
        assert!(
            text(&test).contains("Approval needed"),
            "it was written, not answered"
        );
        press(&mut test, "backspace");
        press(&mut test, "backspace");
        settle(&mut test);
        test.type_text(key);
        wait(&mut test, answer);
    }
}

#[test]
fn an_approval_can_be_clicked_and_read_in_full() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "ask me");
    wait(&mut test, "Approval needed");
    click(&mut test, "command: make install");
    assert!(text(&test).contains("Run: make install") && text(&test).contains("esc back"));
    press(&mut test, "esc");
    settle(&mut test);
    click(&mut test, "[y Allow once]");
    wait(&mut test, "It ran.");
}

#[test]
fn escape_stops_the_turn() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    assert!(text(&test).contains("Working for 0s") && text(&test).contains("■ stop"));
    press(&mut test, "esc");
    wait(&mut test, "Stopped");
    assert!(!text(&test).contains("■ stop"));
}

#[test]
fn an_agent_that_fails_says_why_in_the_thread() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "die");
    wait(&mut test, "out of credit");
    assert!(text(&test).contains("Failed"));
}

#[test]
fn a_missing_dot_is_said_and_not_waited_for() {
    let stage = Stage::new("");
    for (program, says) in [
        ("/no/dot", "did not start"),
        ("", "dot of the dotfiles is missing"),
    ] {
        let mut world = stage.world();
        world.program = program.into();
        let screen = Screen::new(world, "");
        let link = screen.link();
        let mut test = TestProgram::new(screen, 120, 40);
        Screen::wake_with(&link, test.sender());
        send(&mut test, "hello");
        wait(&mut test, says);
    }
}

#[test]
fn another_agent_goes_on_with_the_thread() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "first words");
    wait(&mut test, "Done now.");
    command(&mut test, "ai");
    test.type_text("aid");
    press(&mut test, "enter");
    assert!(
        text(&test).contains("Now with aider") && text(&test).contains("Aider · Default model ")
    );
    send(&mut test, "go on");
    wait(&mut test, "plain answer to");
    assert!(
        text(&test).contains("Done now."),
        "it was told what was said"
    );
}

#[test]
fn what_is_written_to_a_busy_agent_that_cannot_be_steered_waits() {
    let stage = Stage::new("[ \"$4\" = one ] && sleep 1; echo \"answer to $4\" | tail -n 1");
    let mut test = stage.open(120, 40);
    command(&mut test, "ai");
    test.type_text("aider");
    press(&mut test, "enter");
    send(&mut test, "one");
    test.type_text("two");
    assert!(text(&test).contains("⏎ next"));
    press(&mut test, "enter");
    assert!(text(&test).contains("next: two"));
    wait(&mut test, "answer to one");
    wait(&mut test, "│  two");
    assert!(!text(&test).contains("next: two"));
}

#[test]
fn the_list_is_searched_and_opened() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for (id, title, ago) in [
        ("a", "Sync offline edits", 1440),
        ("b", "Fix the checkout", 7300),
        ("c", "Speed up zsh", 90_000),
    ] {
        store.save(&Stage::head(id, title, ago)).unwrap();
    }
    let mut test = stage.open(120, 30);
    for part in ["24m", "2h", "1d", "feat/offline-sync"] {
        assert!(text(&test).contains(part), "{part}");
    }
    press(&mut test, "tab");
    test.type_text("check");
    assert!(!text(&test).contains("Speed up zsh"));
    press(&mut test, "enter");
    assert!(
        text(&test).contains("harbor / Fix the checkout") && text(&test).contains("Speed up zsh")
    );
    click(&mut test, "Speed up zsh");
    assert!(text(&test).contains("harbor / Speed up zsh"));
    press(&mut test, "tab");
    test.type_text("nothing");
    assert!(text(&test).contains("No thread found"));
}

#[test]
fn threads_are_pinned_settled_and_deleted_from_the_menu() {
    let stage = Stage::new("");
    let store = stage.world().store;
    store.save(&Stage::head("a", "Older", 1440)).unwrap();
    store.save(&Stage::head("b", "Newer", 60)).unwrap();
    let mut test = stage.open(120, 30);
    click(&mut test, "Older");
    command(&mut test, "pin");
    assert_eq!(store.heads()[0].title, "Older");
    command(&mut test, "pin");
    command(&mut test, "settle");
    assert!(store.heads()[1].settled && text(&test).contains("Archived"));
    command(&mut test, "delete");
    assert_eq!(store.heads().len(), 1);
    assert!(!text(&test).contains("Older") && text(&test).contains("What should we build"));
}

#[test]
fn files_and_skills_are_offered_as_they_are_typed() {
    let stage = Stage::new("");
    git(&stage);
    fs::create_dir(stage.folder.path.join("harbor/src")).unwrap();
    fs::write(stage.folder.path.join("harbor/src/queue.ts"), "").unwrap();
    let mut test = stage.open(120, 30);
    test.type_text("look at @que");
    wait(&mut test, "› src/queue.ts");
    press(&mut test, "enter");
    assert!(text(&test).contains("look at @src/queue.ts"));
    test.type_text("$rev");
    press(&mut test, "tab");
    assert!(text(&test).contains("/review"));
    assert!(text(&test).contains("look at"), "the rest stays");
}

#[test]
fn a_message_that_begins_with_a_slash_can_be_sent() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 30);
    send(&mut test, "/unknown to dot");
    wait(&mut test, "Done now.");
}

#[test]
fn the_diff_of_a_turn_is_shown() {
    let stage = Stage::new(AGENT);
    git(&stage);
    let mut test = stage.open(120, 40);
    send(&mut test, "go");
    wait(&mut test, "Open diff");
    click(&mut test, "Open diff");
    wait(&mut test, "+changed");
    press(&mut test, "esc");
    assert!(text(&test).contains("Open diff"));
    command(&mut test, "diff");
    wait(&mut test, "+changed");
}

#[test]
fn access_is_changed_with_a_key_and_full_access_is_not_remembered() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    for label in ["Auto-accept edits", "· Auto ", "Full access"] {
        press(&mut test, "shift+tab");
        assert!(text(&test).contains(label), "{label}");
    }
    send(&mut test, "go");
    wait(&mut test, "Done now.");
    assert!(
        fs::read_to_string(stage.folder.path.join("dot.log"))
            .unwrap()
            .contains("bypassPermissions")
    );
    command(&mut test, "clear");
    assert!(text(&test).contains("Supervised"));
}

#[test]
fn leaving_while_an_agent_works_is_asked_twice() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    press(&mut test, "ctrl+d");
    assert!(!test.is_finished() && text(&test).contains("1 agent works still. Ctrl+D again"));
    press(&mut test, "ctrl+d");
    assert!(test.is_finished());
    let mut test = stage.open(120, 40);
    test.type_text("words");
    press(&mut test, "ctrl+c");
    assert!(!test.is_finished() && !text(&test).contains("words"));
    press(&mut test, "ctrl+c");
    assert!(!test.is_finished() && text(&test).contains("Ctrl+C again leaves."));
    press(&mut test, "ctrl+c");
    assert!(test.is_finished());
}

#[test]
fn a_draft_waits_in_its_thread() {
    let stage = Stage::new("");
    stage
        .world()
        .store
        .save(&Stage::head("a", "Other", 60))
        .unwrap();
    let mut test = stage.open(120, 30);
    click(&mut test, "Other");
    test.type_text("half a thought");
    click(&mut test, "+ New");
    assert!(!text(&test).contains("half a thought"));
    click(&mut test, "Other");
    assert!(text(&test).contains("half a thought"));
}

#[test]
fn every_size_is_drawn_without_a_line_too_wide() {
    let stage = Stage::new("");
    let store = stage.world().store;
    store
        .save(&Stage::head(
            "a",
            "日本語のタイトル with more words in it",
            60,
        ))
        .unwrap();
    store
        .append(
            "a",
            &[Item::User("x ".repeat(200)), Item::Agent("y ".repeat(900))],
        )
        .unwrap();
    let mut test = stage.open(200, 50);
    click(&mut test, "日本語");
    for columns in (1..200).step_by(7) {
        for rows in [1, 9, 10, 15, 16, 24, 50] {
            test.resize(columns, rows);
            let frame = frame::draw(test.model());
            assert!(frame.lines.len() <= usize::from(rows), "{columns}x{rows}");
            for line in &frame.lines {
                assert!(
                    petitcarnets::style::width(line) <= usize::from(columns),
                    "{columns}x{rows}: {line:?}"
                );
            }
        }
    }
}

#[test]
fn a_title_cut_short_keeps_its_ground_to_the_mark() {
    let stage = Stage::new("");
    let mut world = stage.world();
    world.plain = false;
    world
        .store
        .save(&Stage::head("a", &"long title ".repeat(9), 60))
        .unwrap();
    let mut test = TestProgram::new(Screen::new(world, ""), 120, 30);
    click(&mut test, "long title");
    let screen = test.screen();
    let mark = (0..32)
        .filter_map(|x| screen.cell(x, 4))
        .find(|c| c.text() == "…");
    let first = screen.cell(1, 4).unwrap();
    assert!(first.style().contains("48"));
    assert_eq!(
        mark.unwrap().style().contains("48"),
        first.style().contains("48")
    );
}

#[test]
fn the_keys_below_the_box_are_named_whole_or_not_at_all() {
    let stage = Stage::new("");
    for columns in 24..100 {
        let picture = text(&stage.open(columns, 24));
        assert!(!picture.lines().last().unwrap().contains('…'), "{columns}");
    }
}

#[test]
fn a_person_who_scrolled_up_stays_where_they_read() {
    let stage = Stage::new("");
    let store = stage.world().store;
    store.save(&Stage::head("a", "Long", 60)).unwrap();
    let lines: Vec<String> = (0..200).map(|n| format!("- line {n}")).collect();
    store
        .append(
            "a",
            &[Item::User("x".into()), Item::Agent(lines.join("\n"))],
        )
        .unwrap();
    let mut test = stage.open(100, 30);
    click(&mut test, "Long");
    assert!(text(&test).contains("line 199"));
    press(&mut test, "pgup");
    assert!(!text(&test).contains("line 199") && text(&test).contains("below"));
    test.bytes("\x1b[<65;60;10M".repeat(9));
    assert!(text(&test).contains("line 199"));
}
