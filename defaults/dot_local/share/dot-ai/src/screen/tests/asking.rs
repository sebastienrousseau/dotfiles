// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The commands and keys of Claude Code, which do the same with every agent.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::commands::{Command, KEYS, TABLE};
use super::super::*;
use super::stage::{
    AGENT, Stage, click, command, finish, hides, press, send, settle, shows, text, wait,
};
use crate::provider::{Progress, Tool};
use crate::threads::Item;
use crate::watch::Event;
use petitcarnets::testing::TestProgram;
use std::collections::HashSet;
use std::fs;

/// The thread "Kept" with these items, opened.
fn thread(stage: &Stage, items: &[Item]) -> TestProgram<Screen> {
    let store = stage.world().store;
    let mut head = Stage::head("a", "Kept", 60);
    head.folder = stage.world().folder.to_string_lossy().into_owned();
    store.save(&head).unwrap();
    store.append("a", items).unwrap();
    let mut test = stage.open(120, 50);
    click(&mut test, "Kept");
    test
}

fn said() -> Vec<Item> {
    let tool = Tool {
        id: "t".into(),
        kind: crate::provider::Kind::Run,
        title: "make".into(),
        output: String::new(),
        progress: Progress::Done,
    };
    vec![
        Item::User("the question".into()),
        Item::Tool(tool),
        Item::Agent("the answer".into()),
        Item::Note("a note".into()),
        Item::Worked(3),
    ]
}

#[test]
fn every_command_of_claude_code_that_makes_sense_here_is_one() {
    let cheatsheet = "help init clear reset new compact btw model cost usage context memory \
        permissions allowed-tools config settings plan diff copy export mcp agents hooks skills \
        simplify status doctor checkup feedback bug resume continue login logout exit quit \
        background bg branch fork rename stop \
        rewind undo checkpoint review security-review tasks";
    for name in cheatsheet.split_whitespace() {
        assert!(Command::named(name).is_some(), "/{name}");
    }
    let mut names = HashSet::new();
    let mut keys = HashSet::new();
    for row in &TABLE {
        for name in std::iter::once(&row.name).chain(row.others) {
            assert!(names.insert(*name), "/{name} is two commands");
        }
        assert!(row.key.is_empty() || keys.insert(row.key), "{}", row.key);
        assert_eq!(row.command.row().name, row.name);
    }
}

#[test]
fn a_command_does_the_same_with_every_agent() {
    let stage = Stage::new("");
    for agent in ["claude", "codex", "aider"] {
        let mut test = stage.open(120, 50);
        command(&mut test, &format!("ai {agent}"));
        assert_eq!(test.model().talk().head.agent, agent);
        command(&mut test, "model tiny");
        assert_eq!(test.model().talk().head.model, "tiny");
        command(&mut test, "help");
        shows(&test, "Commands and keys");
        press(&mut test, "esc");
        command(&mut test, "exit");
        assert!(test.is_finished(), "{agent}");
    }
}

#[test]
fn a_command_is_found_by_its_names_alone() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 50);
    for (typed, first) in [
        ("/cost", "› /usage"),
        ("/new", "› /clear"),
        ("/co", "› /context"),
    ] {
        test.type_text(typed);
        shows(&test, first);
        press(&mut test, "ctrl+c");
        press(&mut test, "ctrl+c");
    }
    // Words that only stand beside a command do not open it.
    test.type_text("/the");
    hides(&test, "› /");
    press(&mut test, "enter");
    wait(&mut test, "Done now.");
    shows(&test, "/the");
}

/// The new thread has what was said and none of what is the old one's alone:
/// with its session, two threads would write into one.
#[test]
fn a_fork_is_a_thread_of_its_own() {
    let stage = Stage::new("");
    let mut head = Stage::head("a", "Kept", 60);
    head.session = "its-session".into();
    (head.pinned, head.settled) = (true, true);
    let store = stage.world().store;
    store.save(&head).unwrap();
    store.append("a", &said()).unwrap();
    let mut test = stage.open(120, 50);
    click(&mut test, "Kept");
    assert_eq!(
        test.model().talk().head,
        head,
        "the old one, as it was kept"
    );
    command(&mut test, "fork");
    let talk = test.model().talk();
    assert_eq!(talk.items, said());
    let of_its_own = (&*talk.head.id, &*talk.head.session, &*talk.head.title);
    assert_eq!(of_its_own, ("", "", ""));
    assert!(!talk.head.pinned && !talk.head.settled);
    assert_eq!(
        (&talk.head.agent, &talk.head.folder),
        (&head.agent, &head.folder)
    );
}

#[test]
fn tab_writes_the_command_to_add_words_to_it() {
    let stage = Stage::new("");
    let mut test = stage.open(120, 50);
    test.type_text("/mod");
    press(&mut test, "tab");
    assert_eq!(test.model().composer.value(), "/model ");
    test.type_text("tiny");
    press(&mut test, "enter");
    shows(&test, "Claude Code · tiny");
    command(&mut test, "permissions edits");
    shows(&test, "Auto-accept edits");
    command(&mut test, "permissions nonsense");
    shows(&test, "Nothing found");
}

#[test]
fn a_command_with_words_it_has_no_use_for_is_not_done() {
    let stage = Stage::new("");
    let mut test = thread(&stage, &said());
    command(&mut test, "delete the old tests");
    shows(&test, "/delete takes no words, so nothing was done.");
    assert_eq!(test.model().composer.value(), "/delete the old tests");
    assert_eq!(stage.world().store.heads().len(), 1);
}

#[test]
fn the_agents_own_commands_stand_below() {
    let own = r#""models":[{"value":"big","displayName":"Big 9"}],"commands":[{"name":"clear","description":"Not this one"},{"name":"deploy","description":"Ship it"}]"#;
    let models = r#""models":[{"value":"big","displayName":"Big 9"}]"#;
    let stage = Stage::new(&AGENT.replace(models, own));
    let mut test = stage.open(120, 50);
    send(&mut test, "go");
    wait(&mut test, "Done now.");
    finish(&mut test);
    test.type_text("/dep");
    shows(&test, "› /deploy       Ship it");
    press(&mut test, "enter");
    assert_eq!(test.model().composer.value(), "/deploy ");
    press(&mut test, "ctrl+c");
    test.type_text("/clear");
    hides(&test, "Not this one");
}

#[test]
fn an_agent_shortens_what_it_remembers_in_its_own_way() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 50);
    send(&mut test, "go");
    wait(&mut test, "Done now.");
    finish(&mut test);
    command(&mut test, "compact keep the plan");
    wait(&mut test, "/compact keep the plan");
    finish(&mut test);
    let mut screen = Screen::new(stage.world(), "");
    screen.live[0].talk.head.agent = "aider".into();
    screen.live[0].talk.items = said();
    let _ = screen.run(Command::Compact);
    assert_eq!(
        screen.notice,
        "aider has no way to do this. /clear starts a new thread."
    );
}

#[test]
fn codex_is_asked_to_shorten_in_its_protocol() {
    let codex = r#"while read -r line; do
  echo "$line" >> "$0.in"
  case "$line" in
    *'"initialize"'*) echo '{"id":1,"result":{}}' ;;
    *thread/start*) echo '{"id":3,"result":{"model":"gpt","thread":{"id":"th"}}}' ;;
    *turn/start*) echo '{"method":"turn/started","params":{"turn":{"id":"t1"}}}'; echo '{"method":"turn/completed","params":{"turn":{"id":"t1","status":"completed"}}}' ;;
    *compact/start*) echo '{"method":"turn/started","params":{"turn":{"id":"t2"}}}'; echo '{"method":"turn/completed","params":{"turn":{"id":"t2","status":"completed"}}}' ;;
  esac
done"#;
    let stage = Stage::new(codex);
    let mut test = stage.open(120, 50);
    command(&mut test, "ai codex");
    send(&mut test, "go");
    finish(&mut test);
    command(&mut test, "compact");
    wait(&mut test, "/compact");
    finish(&mut test);
    let heard = fs::read_to_string(stage.folder.path.join("dot.in")).unwrap();
    assert!(heard.contains("thread/compact/start"), "{heard}");
    assert!(
        !heard.contains(r#""/compact""#),
        "it is no message: {heard}"
    );
}

#[test]
fn a_prompt_is_in_the_words_the_agent_has_for_it() {
    let stage = Stage::new("");
    for (agent, command, begins) in [
        ("claude", "init", "/init"),
        (
            "codex",
            "init",
            "Look at this project and write an AGENTS.md",
        ),
        ("claude", "simplify now", "/simplify now"),
        ("aider", "simplify now", "Look at the files changed last."),
        (
            "claude",
            "plan a rewrite",
            "Make a plan for this and change nothing until I agree. a rewrite",
        ),
    ] {
        let mut screen = Screen::new(stage.world(), "");
        screen.live[0].talk.head.agent = agent.into();
        let _ = screen.run_text(&format!("/{command}"));
        let first = &screen.live[0].talk.items[0];
        assert!(
            matches!(first, Item::User(text) if text.starts_with(begins)),
            "{agent} {command}: {first:?}"
        );
    }
}

#[test]
fn a_command_that_needs_words_waits_for_them() {
    let stage = Stage::new("");
    let mut test = thread(&stage, &said());
    for name in ["plan", "btw"] {
        command(&mut test, name);
        assert_eq!(test.model().composer.value(), format!("/{name} "));
        press(&mut test, "ctrl+c");
    }
    command(&mut test, "rename A better name");
    shows(&test, "harbor / A better name");
    assert_eq!(stage.world().store.heads()[0].title, "A better name");
}

#[test]
fn a_question_beside_the_work_leaves_the_work_alone() {
    let stage = Stage::new(AGENT);
    let mut test = thread(&stage, &said());
    command(&mut test, "btw and why?");
    wait(&mut test, "Done now.");
    finish(&mut test);
    assert_eq!(
        stage.world().store.items("a"),
        said(),
        "the first one is as it was"
    );
    let heads = stage.world().store.heads();
    let new = heads.iter().find(|h| h.id != "a").unwrap();
    assert_eq!((heads.len(), new.title.as_str()), (2, "and why?"));
    let kept = stage.world().store.items(&new.id);
    assert_eq!(kept[..5], said()[..], "it has all that was said");
    assert_eq!(kept[5], Item::User("and why?".into()));
}

#[test]
fn a_second_thread_goes_on_from_here() {
    let stage = Stage::new(AGENT);
    let mut test = thread(&stage, &said());
    command(&mut test, "branch");
    shows(&test, "A second thread from here.");
    shows(&test, "the answer");
    assert_eq!(test.model().talk().head.id, "", "it is not kept yet");
}

#[test]
fn a_thread_is_written_to_a_file_that_was_not_there() {
    let stage = Stage::new("");
    let mut test = thread(&stage, &said());
    command(&mut test, "export");
    shows(&test, "Written to ");
    let path = stage.world().folder.join("kept.md");
    assert_eq!(
        fs::read_to_string(&path).unwrap(),
        "# Kept\n\n## You\n\nthe question\n\n- `make`\n\n## Agent\n\nthe answer\n\n> a note\n"
    );
    fs::write(&path, "mine").unwrap();
    command(&mut test, "export");
    shows(&test, "Not written to ");
    assert_eq!(fs::read_to_string(&path).unwrap(), "mine");
    command(&mut test, "export other.md");
    assert!(stage.world().folder.join("other.md").exists());
}

#[test]
fn the_last_answer_is_copied() {
    let stage = Stage::new("");
    let mut test = thread(&stage, &said());
    command(&mut test, "copy");
    shows(&test, "Copied the last answer.");
    // "the answer", as the terminal is given it.
    let output = String::from_utf8_lossy(test.output()).into_owned();
    assert!(output.contains("dGhlIGFuc3dlcg=="), "no clipboard sequence");
}

#[test]
fn dot_is_asked_and_its_answer_is_a_page() {
    let stage = Stage::new(
        r#"[ "$2" = check ] && { echo "no agent" >&2; exit 1; }; [ "$1" = mcp ] || echo "dot said: $*""#,
    );
    let mut test = stage.open(120, 50);
    for (name, says) in [
        ("usage", "dot said: ai cost show"),
        ("status", "dot said: ai status"),
        ("doctor", "no agent"),
        ("mcp", "There is nothing to show."),
    ] {
        command(&mut test, name);
        wait(&mut test, says);
        press(&mut test, "esc");
        hides(&test, says);
    }
    for (program, says) in [
        ("/no/dot", "It did not start"),
        ("", "dot of the dotfiles is missing"),
    ] {
        let mut world = stage.world();
        world.program = program.into();
        let screen = Screen::new(world, "");
        let link = screen.link();
        let mut test = TestProgram::new(screen, 120, 50);
        Screen::wake_with(&link, test.sender());
        command(&mut test, "status");
        wait(&mut test, says);
    }
}

#[test]
fn a_message_is_written_in_the_persons_editor() {
    let stage = Stage::new("");
    let editor = stage.folder.path.join("editor");
    fs::write(
        &editor,
        "printf ' and more\\n' >>\"$2\"; ls -l \"$2\" >\"$1\"",
    )
    .unwrap();
    let seen = stage.folder.path.join("seen");
    let mut world = stage.world();
    world.editor = format!("sh {} {}", editor.display(), seen.display());
    let mut test = TestProgram::new(Screen::new(world, ""), 120, 50);
    test.type_text("a draft");
    press(&mut test, "ctrl+g");
    assert_eq!(test.model().composer.value(), "a draft and more");
    let seen = fs::read_to_string(seen).unwrap();
    assert!(
        seen.starts_with("-rw------- "),
        "for the person alone: {seen}"
    );
    let file = seen.split_whitespace().last().unwrap();
    assert!(
        !std::path::Path::new(file).exists(),
        "it goes when it was read"
    );
}

#[test]
fn an_earlier_message_is_found_also_from_another_thread() {
    let stage = Stage::new("");
    let mut test = thread(&stage, &said());
    press(&mut test, "ctrl+r");
    shows(&test, "› the question");
    press(&mut test, "esc");
    click(&mut test, "+ New");
    press(&mut test, "ctrl+r");
    test.type_text("quest");
    press(&mut test, "enter");
    assert_eq!(test.model().composer.value(), "the question");
}

#[test]
fn how_full_the_memory_is_is_said_when_it_is_known() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    let _ = screen.run(Command::Context);
    assert!(screen.notice.contains("has not said yet"));
    screen.live[0].talk.context = Some((24_000, 200_000));
    let _ = screen.run(Command::Context);
    assert_eq!(
        screen.notice,
        "The agent's memory is 12% full: 24k of 200k tokens."
    );
}

#[test]
fn the_keys_are_those_of_claude_code() {
    let stage = Stage::new(AGENT);
    let mut test = thread(&stage, &said());
    test.type_text("?");
    shows(&test, "Commands and keys");
    for (key, _) in KEYS {
        assert!(
            test.model()
                .page
                .as_ref()
                .unwrap()
                .lines
                .iter()
                .any(|l| l.contains(key)),
            "{key}"
        );
    }
    press(&mut test, "esc");
    for key in ["left", "ctrl+b", "tab"] {
        press(&mut test, key);
        assert_eq!(test.model().focus, Focus::Threads, "{key}");
        press(&mut test, "right");
        assert_eq!(test.model().focus, Focus::Composer, "{key}");
    }
    test.type_text("why?");
    press(&mut test, "left");
    press(&mut test, "ctrl+d");
    assert_eq!(
        test.model().composer.value(),
        "why",
        "they are the box's own in a full one"
    );
    press(&mut test, "esc");
    shows(&test, "Esc again empties the box.");
    test.type_text("n");
    press(&mut test, "esc");
    assert_eq!(
        test.model().composer.value(),
        "whyn",
        "it was not the same key twice"
    );
    press(&mut test, "esc");
    assert_eq!(test.model().composer.value(), "");
    press(&mut test, "ctrl+l");
    shows(&test, "the answer");
    press(&mut test, "ctrl+d");
    assert!(test.is_finished());
}

#[test]
fn a_key_stops_the_agent_before_it_leaves() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 50);
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    press(&mut test, "ctrl+c");
    wait(&mut test, "Stopped");
    shows(&test, "Ctrl+C again leaves.");
    press(&mut test, "up");
    press(&mut test, "ctrl+c");
    press(&mut test, "ctrl+c");
    assert!(
        !test.is_finished(),
        "another key came between: {}",
        text(&test)
    );
    press(&mut test, "ctrl+c");
    assert!(test.is_finished());
}

#[test]
fn a_thread_of_the_list_is_opened_by_its_number() {
    let stage = Stage::new("");
    let store = stage.world().store;
    for (id, title, ago) in [("a", "One", 1), ("b", "Two", 2)] {
        store.save(&Stage::head(id, title, ago)).unwrap();
    }
    let mut test = stage.open(120, 50);
    press(&mut test, "alt+2");
    shows(&test, "harbor / Two");
    press(&mut test, "alt+1");
    shows(&test, "harbor / One");
    press(&mut test, "alt+9");
    press(&mut test, "alt+0");
    shows(&test, "harbor / One");
}

#[test]
fn the_skills_are_a_command_too() {
    let mut test = Stage::new("").open(120, 50);
    command(&mut test, "skills");
    shows(&test, "› review");
}

#[test]
fn an_editor_that_cannot_be_used_leaves_the_message_alone() {
    let stage = Stage::new("");
    let mut world = stage.world();
    // It takes the file away.
    world.editor = "rm".into();
    let mut screen = Screen::new(world, "");
    screen.ticks = 987_654;
    let name = format!("dot-ai-{}-{}.md", std::process::id(), screen.ticks);
    let path = std::env::temp_dir().join(name);
    let mut test = TestProgram::new(screen, 120, 50);
    test.type_text("a draft");
    press(&mut test, "ctrl+g");
    shows(&test, "What you wrote cannot be read: ");
    fs::write(&path, "somebody else's").unwrap();
    press(&mut test, "ctrl+g");
    shows(&test, "The editor was not opened: ");
    assert_eq!(fs::read_to_string(&path).unwrap(), "somebody else's");
    fs::remove_file(path).unwrap();
    assert_eq!(test.model().composer.value(), "a draft");
}

#[test]
fn the_history_ends_after_two_hundred_messages() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    screen.live[0].talk.items = (0..300).map(|n| Item::User(n.to_string())).collect();
    let menu = screen.history_menu();
    let first = &menu.found()[0].label;
    assert_eq!((menu.found().len(), first.as_str()), (200, "299"));
}

#[test]
fn a_thread_without_a_name_is_written_all_the_same() {
    let stage = Stage::new(AGENT);
    let mut test = thread(&stage, &said());
    command(&mut test, "rename ???");
    command(&mut test, "export");
    assert!(stage.world().folder.join("thread.md").exists());
    command(&mut test, "feedback");
    shows(&test, "Say it at https://");
    command(&mut test, "rename");
    shows(&test, "Write the new name of the thread");
    press(&mut test, "esc");
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    command(&mut test, "compact");
    shows(&test, "stop it first, or wait");
}

#[test]
fn a_row_of_the_table_is_what_it_was_given() {
    let made = std::hint::black_box(super::super::commands::row)(
        Command::Help,
        "help",
        &["h"],
        "Shows help",
        "?",
    );
    assert_eq!((made.command, made.name), (Command::Help, "help"));
    assert_eq!(
        (made.others, made.says, made.key),
        (&["h"][..], "Shows help", "?")
    );
}

#[test]
fn a_command_of_claude_code_that_is_done_elsewhere_says_how() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(160, 40);
    let all = "add-dir effort fast theme color tui vim sandbox ide desktop app keybindings \
        statusline terminal-setup focus remote-control rc mobile teleport remote-env web-setup schedule loop pr-comments \
        autofix-pr release-notes voice";
    for name in all.split_whitespace() {
        test.type_text(&format!("/{name} words"));
        press(&mut test, "enter");
        assert_ne!(test.model().notice, "", "/{name}");
        assert_eq!(test.model().talk().items, [], "/{name} is no message");
        press(&mut test, "ctrl+c");
    }
    send(&mut test, "!ls");
    shows(&test, "Nothing is run from here.");
    press(&mut test, "ctrl+c");
    // An agent that has such a command of its own does it.
    let own = crate::provider::Own {
        name: "vim".into(),
        says: String::new(),
    };
    let mut screen = Screen::new(stage.world(), "");
    screen.live[0].talk.commands.push(own);
    assert!(!screen.is_elsewhere("/vim") && !screen.is_elsewhere("/unknown"));
}

#[test]
fn a_command_that_starts_an_ai_tool_is_no_paid_prompt_by_accident() {
    let stage = Stage::new(AGENT);
    let asks = "run it in a shell. Enter again sends it";
    for text in [
        "cd ~/Code/draft && claude --resume f9505b79",
        "cd a && cd b && codex resume",
        "claude -c",
        "cd x && claude",
    ] {
        let mut test = stage.open(120, 50);
        test.type_text(text);
        press(&mut test, "enter");
        shows(&test, asks);
        assert_eq!(test.model().composer.value(), text, "it is still there");
        assert!(test.model().talk().items.is_empty(), "nothing was sent");
    }
    // The person means it: the key again.
    let mut test = stage.open(120, 50);
    test.type_text("claude -c");
    press(&mut test, "enter");
    press(&mut test, "enter");
    wait(&mut test, "Done now.");
    // Another key between is another thought: it asks anew.
    let mut test = stage.open(120, 50);
    test.type_text("claude -c");
    press(&mut test, "enter");
    test.type_text("x");
    press(&mut test, "enter");
    shows(&test, asks);
}

#[test]
fn a_message_about_a_command_is_sent_at_once() {
    let stage = Stage::new(AGENT);
    for text in [
        "claude is slow, why?",
        "explain cd x && claude --resume",
        "claude",
        "cd x && make test",
        "cd x && make",
        "make -j8",
        "codex resumes badly",
    ] {
        let mut test = stage.open(120, 50);
        send(&mut test, text);
        wait(&mut test, "Done now.");
    }
    // In a thread that has begun it may well be an answer.
    let mut test = stage.open(120, 50);
    send(&mut test, "hello");
    wait(&mut test, "Done now.");
    send(&mut test, "claude --resume x");
    hides(&test, "run it in a shell");
}

/// What the rest of `dot` was told last of the session `s1`.
fn told(stage: &Stage) -> String {
    let record = stage.folder.path.join("agents/claude/s1.json");
    let event = fs::read(record).ok().and_then(|r| Event::parse(&r));
    event.map_or(String::new(), |event| {
        assert!(event.folder.ends_with("/harbor"), "{}", event.folder);
        event.state
    })
}

#[test]
fn the_rest_of_dot_knows_of_an_agent_that_waits_for_the_person() {
    let stage = Stage::new(AGENT);
    let mut test = stage.open(120, 50);
    assert_eq!(told(&stage), "", "nothing was asked of an agent yet");
    send(&mut test, "hello");
    wait(&mut test, "Done now.");
    finish(&mut test);
    assert_eq!(told(&stage), "idle");
    send(&mut test, "ask me");
    wait(&mut test, "make install");
    assert_eq!(told(&stage), "blocked");
    settle(&mut test);
    test.type_text("y");
    wait(&mut test, "It ran.");
    finish(&mut test);
    assert_eq!(told(&stage), "idle");
    send(&mut test, "wait");
    wait(&mut test, "Working on it");
    assert_eq!(told(&stage), "running");
    drop(test);
    assert_eq!(told(&stage), "gone", "the screen ended, and its agent");
}

#[test]
fn a_session_that_a_thread_leaves_is_gone() {
    let stage = Stage::new(AGENT);
    let mut screen = Screen::new(stage.world(), "");
    let later = || 1_000_060;
    let head = &mut screen.live[0].talk.head;
    (head.agent, head.session) = ("claude".into(), "s1".into());
    head.folder = "/harbor".into();
    screen.live[0].talk.state = State::Working;
    screen.tell();
    assert_eq!(told(&stage), "running");
    screen.live[0].talk.head.session = "s2".into();
    screen.world.now = later;
    screen.tell();
    assert_eq!(told(&stage), "gone");
    let gone = fs::read(stage.folder.path.join("agents/claude/s1.json")).unwrap();
    let gone = Event::parse(&gone).unwrap();
    assert_eq!(
        (gone.event.as_str(), gone.second),
        ("SessionEnd", 1_000_060)
    );
    let other = stage.folder.path.join("agents/claude/s2.json");
    let other = Event::parse(&fs::read(other).unwrap()).unwrap();
    assert_eq!(other.state, "running");
}
