// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the menus offer, and what their commands do.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::{
    AGENT, Stage, click, command, finish, hides, press, send, settle, shows, text, wait,
};
use crate::threads::Item;
use petitcarnets::Model as _;
use petitcarnets::testing::TestProgram;
use std::fs;

#[test]
fn a_menu_is_moved_through_narrowed_and_closed() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 40);
    command(&mut test, "ai");
    shows(&test, "› Claude Code");
    press(&mut test, "down");
    shows(&test, "› Codex CLI");
    press(&mut test, "ctrl+n");
    shows(&test, "› Aider");
    press(&mut test, "down");
    shows(&test, "› Aider");
    press(&mut test, "ctrl+p");
    press(&mut test, "up");
    press(&mut test, "up");
    shows(&test, "› Claude Code");
    test.type_text("aidx");
    shows(&test, "Nothing found");
    press(&mut test, "backspace");
    shows(&test, "› Aider");
    press(&mut test, "esc");
    hides(&test, "› Aider");
    command(&mut test, "ai");
    test.type_text("zzz");
    press(&mut test, "enter");
    hides(&test, "Nothing found");
    shows(&test, "Claude Code · Default model");
    command(&mut test, "ai");
    click(&mut test, "Codex CLI");
    shows(&test, "Codex CLI · Default model");
    command(&mut test, "ai");
    click(&mut test, "What should we build");
    hides(&test, "› Claude Code");
    command(&mut test, "ai");
    press(&mut test, "ctrl+c");
    hides(&test, "› Claude Code");
    assert!(!test.is_finished());
}

#[test]
fn a_model_is_chosen_from_the_list_or_named() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    press(&mut test, "alt+p");
    test.type_text("own-model");
    shows(&test, "Enter uses this name");
    press(&mut test, "enter");
    shows(&test, "Claude Code · own-model");
    send(&mut test, "go");
    wait(&mut test, "Done now.");
    finish(&mut test);
    let words = fs::read_to_string(stage.folder.path.join("dot.log")).unwrap();
    assert!(words.contains("--model own-model"), "{words}");
    press(&mut test, "alt+p");
    test.type_text("big");
    press(&mut test, "enter");
    shows(&test, "Claude Code · Big 9");
    press(&mut test, "alt+p");
    shows(&test, "in use");
    test.type_text("own choice");
    press(&mut test, "enter");
    shows(&test, "Claude Code · Default model");
}

#[test]
fn a_menu_changes_nothing_while_the_agent_works() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 40);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    press(&mut test, "shift+tab");
    shows(&test, "The agent works: stop it first, or wait.");
    for (menu, choice) in [("ai", "codex"), ("model", "other")] {
        command(&mut test, menu);
        test.type_text(choice);
        press(&mut test, "enter");
        shows(&test, "The agent works: stop it first, or wait.");
    }
    shows(&test, "Claude Code · ");
    shows(&test, "Supervised");
    command(&mut test, "delete");
    shows(&test, "Working on it");
    command(&mut test, "stop");
    wait(&mut test, "Stopped");
}

#[test]
fn a_command_that_cannot_be_done_now_is_not_done() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 40);
    command(&mut test, "diff");
    shows(&test, "/diff has nothing to do here now.");
    press(&mut test, "esc");
    let before = text(&test);
    assert!(test.model().page.is_none());
    press(&mut test, "esc");
    press(&mut test, "enter");
    assert_eq!(text(&test), before);
    test.type_text("/");
    for absent in ["/stop", "/diff", "/commit", "/pin", "/delete"] {
        hides(&test, absent);
    }
}

#[test]
fn the_commands_menu_leaves() {
    let mut test = Stage::new("").open(120, 40);
    test.type_text("/quit");
    press(&mut test, "enter");
    assert!(test.is_finished());
}

#[test]
fn a_screen_without_an_agent_says_how_to_get_one() {
    let stage = Stage::new("");
    let mut world = stage.world();
    world.agents.clear();
    let test = TestProgram::new(Screen::new(world, ""), 120, 30);
    shows(&test, "No agent is installed");
}

#[test]
fn what_needs_the_terminal_is_given_it() {
    let stage = Stage::new("");
    let screen = Screen::new(stage.world(), "");
    let words = |command| {
        let program = screen.program_of(command);
        let words = program.get_args().map(|w| w.to_string_lossy().into_owned());
        assert_eq!(program.get_current_dir(), Some(&*stage.world().folder));
        words.skip(3).collect::<Vec<_>>().join(" ")
    };
    let commit = "sh -c git add --all && git commit";
    assert_eq!(words(Command::Commit), commit);
    let push = "git push --set-upstream origin HEAD";
    assert_eq!(words(Command::Push), push);
    assert_eq!(words(Command::PullRequest), "gh pr create");
    let own = format!("{} ai start claude", stage.world().program);
    assert_eq!(words(Command::Native), own);
    let login = format!("{} ai login claude", stage.world().program);
    assert_eq!(words(Command::Login), login);
    assert!(words(Command::Memory).ends_with(" true CLAUDE.md"));
    let mut world = stage.world();
    world.program.clear();
    let without = Screen::new(world, "");
    for command in [Command::Native, Command::Login] {
        let program = without.program_of(command);
        let last = program.get_args().last().unwrap().to_string_lossy();
        assert!(last.contains("dot of the dotfiles is missing"), "{last}");
    }
    let mut screen = Screen::new(stage.world(), "");
    screen.live[0].talk.head.agent = "codex".into();
    let memory = screen.program_of(Command::Memory);
    assert_eq!(memory.get_args().last().unwrap(), "AGENTS.md");
}

#[test]
fn a_thread_that_cannot_be_kept_or_deleted_says_so() {
    let stage = Stage::new(AGENT);
    let threads = stage.folder.path.join("threads");
    fs::write(&threads, "this is no folder").unwrap();
    let mut test = stage.open(120, 40);
    send(&mut test, "wait");
    shows(&test, "This thread cannot be saved: ");
    press(&mut test, "esc");
    wait(&mut test, "Stopped");
    command(&mut test, "delete");
    shows(&test, "The thread cannot be deleted: ");
}

#[test]
fn two_questions_are_counted_and_two_agents_too() {
    let two = AGENT.replace(
        r#""permission_suggestions":[{"type":"x"}]}}'"#,
        r#""permission_suggestions":[{"type":"x"}]}}' '{"type":"control_request","request_id":"r","request":{"subtype":"can_use_tool","tool_name":"Edit","input":{"file_path":"a.txt"}}}'"#,
    );
    let two = two.replace("*ask*) echo", "*ask*) printf '%s\\n'");
    let stage = Stage::new(&two.replace(r#"say "I leave it."; end"#, r#"say "I leave it.""#));
    let mut test = stage.open(120, 40);
    send(&mut test, "ask me");
    wait(&mut test, "1 of 2");
    settle(&mut test);
    test.type_text("n");
    wait(&mut test, "Approval needed: change files");
    command(&mut test, "clear");
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    press(&mut test, "ctrl+d");
    shows(&test, "2 agents work still.");
}

#[test]
fn a_message_stopped_before_it_was_sent_is_not_sent() {
    let stage = Stage::new(AGENT);
    for agent in ["claude", "aider"] {
        let mut screen = Screen::new(stage.world(), "");
        screen.live[0].talk.head.agent = agent.into();
        // Nobody hears yet that the project was looked at.
        screen.send("go");
        assert!(screen.live[0].held.is_some());
        screen.stop();
        let live = &screen.live[0];
        assert!(!live.talk.is_busy() && live.held.is_none(), "{agent}");
        let stopped = Item::Note("Stopped".into());
        assert!(live.talk.items.contains(&stopped), "{agent}");
        assert!(live.process.is_none(), "{agent}");
    }
    assert!(!stage.folder.path.join("dot.log").exists());
}

#[test]
fn nothing_moves_where_the_person_wants_no_motion() {
    let stage = Stage::new(AGENT);
    let mut pictures = Vec::new();
    for still in [true, false] {
        let mut world = stage.world();
        world.still = still;
        let screen = Screen::new(world, "");
        let link = screen.link();
        let mut test = TestProgram::new(screen, 120, 40);
        Screen::wake_with(&link, test.sender());
        send(&mut test, "wait");
        wait(&mut test, "Working on it");
        let is_blinking = test.model().view().cursor.is_some_and(|c| c.blink);
        assert_eq!(is_blinking, !still);
        let written = test.output().len();
        let before = text(&test);
        for _ in 0..5 {
            test.advance(Duration::from_millis(100));
        }
        assert_eq!(text(&test) == before, still);
        assert_eq!(test.output().len() == written, still, "nothing is drawn");
        pictures.push(before);
    }
    assert!(pictures[0].contains("• Working\n") && pictures[1].contains(" Working for 0s"));
}
