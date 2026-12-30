// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What happens seldom: news that comes late, and threads that lack
//! something.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::commands::Command;
use super::super::*;
use super::stage::{AGENT, Stage, click, command, finish, git, press, send, shows, wait};
use crate::provider::{Kind, Question};
use petitcarnets::testing::TestProgram;

#[test]
fn a_message_waits_while_the_changes_are_counted() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    screen.live[0].counting = true;
    screen.send("later");
    let live = &screen.live[0];
    assert_eq!(live.talk.queue, ["later"]);
    assert!(live.held.is_none() && live.talk.items.is_empty());
}

#[test]
fn a_message_added_before_the_agent_began_is_held_with_the_first() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    // Nobody hears yet that the project was looked at.
    screen.send("one");
    let one = screen.live[0].held.as_ref().unwrap().len();
    screen.take(0, vec![crate::conversation::Step::End]);
    assert_eq!(screen.live[0].held.as_ref().unwrap().len(), one + 1);
    assert_eq!(screen.runs, 1, "it was not done");
}

#[test]
fn news_of_a_thread_that_is_gone_changes_nothing() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    let tree = String::new;
    let gone = || "gone".to_owned();
    let news = vec![
        News::Agent(9, crate::process::Signal::Line("x".into())),
        News::Before(9, Some(tree())),
        News::Changed(gone(), tree(), tree(), Vec::new()),
        News::Branch(gone(), "main".into()),
    ];
    let _ = screen.hear(news);
    let live = &screen.live[0];
    assert!(live.before.is_none() && live.talk.items.is_empty());
    assert_eq!(live.talk.head.branch, "");
}

#[test]
fn what_waited_in_a_thread_not_shown_becomes_its_draft() {
    let stage = Stage::new(&AGENT.replace("*interrupt*) end ;;", ""));
    let agent = stage.folder.path.join("dot");
    let aider = r#"[ "$2" = run ] && { sleep 1; echo broken >&2; exit 1; }"#;
    let script = std::fs::read_to_string(&agent).unwrap();
    std::fs::write(
        &agent,
        script
            .replace("say() {", &format!("{aider}\nsay() {{"))
            .replace(r#"[ "$2" = run ] && { echo"#, "false && { echo"),
    )
    .unwrap();
    let mut test = stage.open(120, 40);
    command(&mut test, "ai");
    test.type_text("aider");
    press(&mut test, "enter");
    send(&mut test, "first");
    send(&mut test, "second");
    assert_eq!(test.model().talk().queue, ["second"]);
    command(&mut test, "clear");
    assert_ne!(test.model().at, 0);
    finish(&mut test);
    assert_eq!(test.model().live[0].draft, "second");
    assert!(test.model().live[0].talk.queue.is_empty());
    assert_eq!(test.model().composer.value(), "");
}

#[test]
fn a_command_gets_the_terminal_and_gives_it_back() {
    // It ends the shell that would wait for the person's Enter.
    let stage = Stage::new(r#"echo "$*" > "$0.ran"; kill $PPID"#);
    let mut screen = Screen::new(stage.world(), "");
    let _ = screen.run(Command::Commit);
    let mut test = TestProgram::new(screen, 120, 40);
    super::stage::command(&mut test, "open");
    let ran = std::fs::read_to_string(stage.folder.path.join("dot.ran"));
    assert_eq!(ran.unwrap(), "ai start claude\n");
    // The desktop's light and dark are for this screen alone.
    let output = String::from_utf8_lossy(test.output()).into_owned();
    let mut asks = output.split("\x1b[?2031").skip(1).map(|rest| &rest[..1]);
    assert_eq!(asks.by_ref().collect::<String>(), "hlh");
    shows(&test, "What should we build");
}

#[test]
fn a_page_of_changes_marks_what_came_and_what_went() {
    let mut world = Stage::new("").world();
    world.plain = false;
    let mut screen = Screen::new(world, "");
    screen.show_page("Changes", "diff a\n--- a\n+++ a\n@@ 1\n-old\n+new\n same");
    let theme = &screen.theme;
    let want = [
        (theme.strong, "diff a"),
        (theme.muted, "--- a"),
        (theme.muted, "+++ a"),
        (theme.accent, "@@ 1"),
        (theme.bad, "-old"),
        (theme.good, "+new"),
        (theme.text, " same"),
    ]
    .map(|(style, line)| style.paint(line));
    assert_eq!(screen.page.as_ref().unwrap().lines, want);
    screen.page = None;
    screen.open_diff(None);
    screen.open_diff(Some((9, 0)));
    assert!(screen.page.is_none(), "there are no changes");
}

#[test]
fn every_kind_of_question_says_what_it_is_about() {
    let mut test = Stage::new("").open(120, 40);
    for (kind, words) in [
        (Kind::Read, "read"),
        (Kind::Fetch, "reach the network"),
        (Kind::Run, "run a command"),
        (Kind::Edit, "change files"),
        (Kind::Other, "use a tool"),
    ] {
        let mut screen = Screen::new(Stage::new("").world(), "");
        let question = Question {
            kind,
            title: "x".into(),
            id: String::new(),
            detail: String::new(),
            lasting: false,
        };
        screen.live[0].talk.questions.push_back(question);
        screen.live[0].talk.state = crate::conversation::State::Asking;
        test = TestProgram::new(screen, 120, 40);
        shows(&test, &format!("Approval needed: {words}"));
    }
    assert!(!test.is_finished());
}

#[test]
fn the_panel_says_how_full_the_agent_is() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    screen.live[0].talk.context = Some((50_000, 200_000));
    let test = TestProgram::new(screen, 160, 40);
    shows(&test, "25% of 200k");
}

#[test]
fn each_agent_is_told_of_a_skill_in_its_own_words() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    for (agent, words) in [
        ("claude", "/review "),
        ("codex", "$review "),
        ("aider", "(use the skill review) "),
    ] {
        screen.live[0].talk.head.agent = agent.into();
        screen.composer.set_value("$rev");
        screen.follow_word();
        let choice = screen.menu.as_ref().and_then(menu::Menu::chosen).unwrap();
        let _ = screen.choose(choice);
        assert_eq!(screen.composer.value(), words);
    }
    // A menu the person opened with a key does not follow what is written.
    screen.menu = Some(screen.agent_menu());
    screen.composer.set_value("$rev");
    screen.follow_word();
    assert_eq!(screen.menu.as_ref().unwrap().source, menu::Source::Own);
}

#[test]
fn a_result_nobody_saw_is_named_in_the_list() {
    let go = r#"say "Working on it"; while [ ! -e "$0.go" ]; do sleep 0.01; done; end"#;
    let stage = Stage::new(&AGENT.replace(r#"say "Working on it""#, go));
    git(&stage);
    let store = stage.world().store;
    store.save(&Stage::head("a", "", 60)).unwrap();
    let mut test = stage.open(120, 40);
    shows(&test, "New thread");
    send(&mut test, "wait");
    command(&mut test, "clear");
    stage.folder.write("dot.go", "");
    wait(&mut test, "Done");
    assert!(test.model().live.iter().any(|l| l.unseen));
    click(&mut test, "Done");
    assert!(test.model().live.iter().all(|l| !l.unseen));
}

#[test]
fn a_project_without_a_letter_has_a_mark_all_the_same() {
    let theme = theme::Theme::plain();
    let plain = petitcarnets::style::Style::new();
    let badge = |name| petitcarnets::style::strip_ansi(&theme.badge(name, plain));
    assert_eq!(
        [badge("--"), badge("shop"), badge("my-shop")],
        ["··", "SH", "MS"]
    );
}

#[test]
fn what_was_copied_is_pasted_with_a_key() {
    let mut test = Stage::new("").open(120, 40);
    let copied = "\x1b]52;c;aGVsbG8=\x07";
    test.bytes(copied);
    assert_eq!(test.model().composer.value(), "", "nobody asked for it");
    press(&mut test, "ctrl+v");
    test.bytes(copied);
    assert_eq!(test.model().composer.value(), "hello");
}

#[test]
fn what_is_not_offered_does_nothing() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    screen.open_thread("gone");
    assert_eq!((screen.at, screen.live.len()), (0, 1));
    screen.open_question();
    assert!(screen.page.is_none(), "nothing is asked");
    assert_eq!(screen.question_lines(80, 20), (Vec::new(), 0));
    screen.live[0].talk.head.agent = "aider".into();
    screen.next_access();
    assert_eq!(
        screen.talk().head.access,
        crate::provider::Access::Supervised
    );
    let question = Question {
        id: "q".into(),
        kind: Kind::Run,
        title: "x".into(),
        detail: String::new(),
        lasting: false,
    };
    screen.live[0].talk.questions.push_back(question);
    screen.answer(crate::provider::Answer::Session);
    assert_eq!(
        screen.talk().questions.len(),
        1,
        "it is offered for once only"
    );
}

#[test]
fn a_turn_that_changed_no_file_says_nothing_of_changes() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    let live = &mut screen.live[0];
    live.talk.head = Stage::head("a", "Kept", 60);
    live.counting = true;
    let tree = String::new;
    let _ = screen.hear(vec![News::Changed("a".into(), tree(), tree(), Vec::new())]);
    assert!(!screen.live[0].counting && screen.talk().items.is_empty());
}

#[test]
fn a_new_thread_has_the_agent_and_model_used_last() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    let used = |agent: &str, model: &str, ago| {
        let mut head = Stage::head(agent, "Kept", ago);
        (head.agent, head.model) = (agent.into(), model.into());
        head
    };
    // One that was removed from the machine since cannot be used.
    screen.heads = vec![
        used("claude", "big", 60),
        used("codex", "small", 30),
        used("gone", "other", 10),
    ];
    let head = screen.new_head();
    assert_eq!((&*head.agent, &*head.model), ("codex", "small"));
}

#[test]
fn a_draft_is_wrapped_to_the_width_of_the_window() {
    let mut test = Stage::new("").open(120, 30);
    test.type_text(&"word ".repeat(12));
    let wide = test.model().composer.width();
    for columns in [50, 120] {
        test.resize(columns, 30);
        let width = test.model().composer.width();
        assert_eq!(width == wide, columns == 120, "{width}");
        assert!(width < columns.into());
    }
}

#[test]
fn full_access_is_not_given_to_the_next_thread() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    let mut head = Stage::head("a", "Kept", 60);
    for (access, next) in [
        (Access::Edits, Access::Edits),
        (Access::Full, Access::Supervised),
    ] {
        head.access = access;
        screen.heads = vec![head.clone()];
        assert_eq!(screen.new_head().access, next);
    }
}

#[test]
fn files_that_come_when_no_menu_waits_are_kept_for_the_next() {
    let stage = Stage::new("");
    let mut screen = Screen::new(stage.world(), "");
    let _ = screen.hear(vec![News::Files(vec!["a.txt".into()])]);
    assert!(screen.menu.is_none());
    screen.composer.set_value("@a");
    screen.follow_word();
    assert_eq!(screen.menu.as_ref().unwrap().found().len(), 1);
}

#[test]
fn a_thread_whose_line_is_gone_is_opened_from_the_list() {
    let stage = Stage::new("");
    let store = stage.world().store;
    store.save(&Stage::head("a", "Kept", 60)).unwrap();
    let mut screen = Screen::new(stage.world(), "");
    std::fs::remove_file(stage.folder.path.join("threads/a.json")).unwrap();
    screen.open_thread("a");
    assert_eq!(screen.talk().head.title, "Kept");
}

#[test]
fn the_chosen_thread_of_many_is_in_sight_among_its_neighbours() {
    let mut screen = Screen::new(Stage::new("").world(), "");
    screen.heads = (0..90)
        .map(|n| Head {
            pinned: n < 30,
            settled: n >= 60,
            ..Stage::head(&format!("i{n}"), &format!("T{n:02}"), 60)
        })
        .collect();
    screen.focus = Focus::Threads;
    for (columns, rows) in [(34, 40), (34, 20), (34, 5)] {
        // One row more than there are: a thread went while it was chosen.
        for row in 0..=90 {
            screen.row = row;
            let lines = screen.sidebar_part(columns, rows).lines;
            let shown: Vec<usize> = lines
                .iter()
                .take(rows)
                .filter_map(|l| l.split_once('T')?.1.get(..2)?.parse().ok())
                .collect();
            let first = shown[0];
            assert!(shown.contains(&(row % 90)), "{rows}: {row} in {shown:?}");
            assert!(
                shown.iter().copied().eq(first..first + shown.len()),
                "{shown:?}"
            );
            let text = lines[..rows.min(lines.len())].join("\n");
            for (name, at) in [("Pinned", 0), ("Archived", 60)] {
                let is_new = shown.contains(&at) && first < at;
                assert!(!is_new || text.contains(name), "{rows}: {row}\n{text}");
                assert!(shown.contains(&at) || !text.contains(name), "{text}");
            }
        }
    }
}
