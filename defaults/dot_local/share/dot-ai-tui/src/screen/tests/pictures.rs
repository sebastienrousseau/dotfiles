// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The whole screen in many windows, compared with `pictures.txt`: each
//! place, each mark and each click. When a change is meant, look at the file
//! that the failing test names and put it there instead.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::stage::Stage;
use crate::changes::File;
use crate::conversation::State;
use crate::provider::{Kind, Model, Progress, Question, Tool};
use crate::threads::Item;
use petitcarnets::style::strip_ansi;
use std::fmt::Write as _;

fn file(path: &str, added: u64, removed: u64) -> File {
    File {
        path: path.into(),
        added,
        removed,
    }
}

fn tool(kind: Kind, title: &str, output: &str, progress: Progress) -> Item {
    Item::Tool(Tool {
        id: title.into(),
        kind,
        title: title.into(),
        output: output.into(),
        progress,
    })
}

fn numbered(word: &str, count: usize) -> String {
    let lines: Vec<String> = (1..=count).map(|n| format!("{word} {n}")).collect();
    lines.join("\n")
}

/// A conversation with something of every kind.
fn items() -> Vec<Item> {
    let answer = "## Plan\n\nIt has **two** parts and `code`, see [docs](https://x.y).\n\n\
                  - one\n- [x] done\n  1. in\n> said\n\n| Name | Size |\n|---|---|\n| a | 10 |\n\
                  | long name | 2 |\n\n```sh\nmake\n```\n---\nEnd.";
    let output = numbered("line", 14);
    vec![
        Item::User("Make the parser faster.\nKeep the tests.".into()),
        Item::Thought("I look at the parser first.".into()),
        tool(Kind::Read, "src/parser.rs", "", Progress::Done),
        tool(Kind::Run, "cargo test", &output, Progress::Failed),
        tool(Kind::Fetch, "docs.rs", "", Progress::Running),
        Item::Agent(answer.into()),
        Item::Changes(
            "a".into(),
            "b".into(),
            vec![file("src/parser.rs", 71, 2), file("notes.md", 0, 5)],
        ),
        Item::Worked(75),
        Item::Note("The agent is Codex CLI now.".into()),
    ]
}

/// A screen with threads of each kind in its list, and that conversation.
fn screen(stage: &Stage) -> Screen {
    let mut screen = Screen::new(stage.world(), "");
    let head = |id: &str, title: &str, ago| Head {
        model: "big".into(),
        ..Stage::head(id, title, ago)
    };
    screen.heads = vec![
        Head {
            pinned: true,
            ..head("p", "Keep in sight", 90)
        },
        head("a", "Faster parser", 30),
        head("b", "Fix the build", 7200),
        Head {
            settled: true,
            ..head("s", "Old work", 200_000)
        },
    ];
    let _ = tea::Model::init(&mut screen);
    let live = &mut screen.live[0];
    live.talk = Conversation::new(head("a", "Faster parser", 30), items());
    live.talk.context = Some((50_000, 200_000));
    live.talk.models = vec![Model {
        id: "big".into(),
        name: "Big 9".into(),
    }];
    live.began = 999_935;
    screen
}

fn question(detail: &str, lasting: bool) -> Question {
    Question {
        id: "q".into(),
        kind: Kind::Run,
        title: "make install".into(),
        detail: detail.into(),
        lasting,
    }
}

/// What is drawn in a window of that size: the rows, where the cursor is, and
/// what a click does.
fn picture(screen: &mut Screen, width: u16, height: u16) -> String {
    screen.size = tea::Size::new(width, height);
    screen.redraw();
    let frame = frame::draw(screen);
    let mut out = String::new();
    for line in &frame.lines {
        let _ = writeln!(out, "{}", strip_ansi(line).trim_end());
    }
    let _ = writeln!(out, "cursor {:?}", frame.cursor);
    for (y, line) in (0..height).zip(&frame.lines) {
        let click = |x: u16| frame.click_at(x.into(), y.into());
        let starts = (0..width).filter(|x| click(*x).is_some());
        let starts = starts.filter(|x| *x == 0 || click(*x) != click(x - 1));
        for x in starts {
            let end = (x..width).find(|to| click(*to) != click(x));
            let end = end.unwrap_or(width);
            let _ = write!(out, "{y}/{x}-{end} {:?}  ", click(x).unwrap());
        }
        assert!(petitcarnets::style::width(line) <= width.into(), "{line}");
    }
    out.trim_end().to_owned() + "\n"
}

type Scene = (&'static str, fn(&mut Screen));

const SCENES: [Scene; 9] = [
    ("a conversation", |_| {}),
    ("scrolled to the start, an output unfolded", |s| {
        s.open.extend([0, 3]);
        s.up = 1000;
    }),
    ("the threads", |s| {
        s.focus = Focus::Threads;
        s.row = 2;
        s.search = "a".into();
    }),
    ("a short question", |s| {
        s.live[0].talk.state = State::Asking;
        let questions = &mut s.live[0].talk.questions;
        questions.push_back(question("command: make install\nreason: to try it", true));
        questions.push_back(question("command: make", false));
    }),
    ("a question that is cut", |s| {
        s.live[0].talk.state = State::Asking;
        let long = numbered("step", 39);
        s.live[0].talk.questions.push_back(question(&long, false));
    }),
    ("messages that wait", |s| {
        s.live[0].talk.state = State::Working;
        s.live[0].talk.queue = ["first", "second", "third"].map(String::from).into();
        s.composer.set_value("one line\nand another");
    }),
    ("the commands", |s| {
        s.menu = Some(s.command_menu());
        s.menu.as_mut().unwrap().move_by(9);
    }),
    ("a model by its name", |s| {
        s.menu = Some(s.model_menu());
        s.menu.as_mut().unwrap().narrow("none such");
    }),
    ("a patch and a notice", |s| {
        s.show_page(
            "notes.md",
            "diff --git\n--- a\n+++ b\n@@ -1 +1 @@\n-old\n+new\n same",
        );
        "Copied.".clone_into(&mut s.notice);
    }),
];

const WINDOWS: [(u16, u16); 4] = [(150, 40), (100, 26), (72, 13), (44, 12)];

/// Compares `drawn` with what is expected, and leaves it where it can be
/// looked at.
fn compare(drawn: &str, name: &str, expected: &str) {
    if drawn != expected {
        let path = std::env::temp_dir().join(name);
        std::fs::write(&path, drawn).unwrap();
        let mut lines = drawn.lines().zip(expected.lines()).enumerate();
        let first = lines.find(|(_, (drawn, expected))| drawn != expected);
        panic!("not as in {name}: see {}\n{first:#?}", path.display());
    }
}

#[test]
fn each_window_shows_what_is_in_the_pictures() {
    let stage = Stage::new("");
    let mut drawn = String::new();
    for (name, set) in SCENES {
        for (width, height) in WINDOWS {
            let mut screen = screen(&stage);
            screen.size = tea::Size::new(width, height);
            set(&mut screen);
            let picture = picture(&mut screen, width, height);
            let _ = writeln!(drawn, "== {name}, {width}x{height}\n{picture}");
        }
    }
    compare(&drawn, "pictures.txt", include_str!("pictures.txt"));
}

/// Each colour code between ⟨ and ⟩, so that it does not run into the word
/// after it: `⟨1⟩dot ai⟨0⟩`.
fn readable(lines: &str) -> String {
    let mut parts = lines.split("\x1b[");
    let mut text = parts.next().unwrap_or_default().to_owned();
    for part in parts {
        let (code, words) = part.split_once('m').expect("only colours are drawn");
        let _ = write!(text, "⟨{code}⟩{words}");
    }
    text
}

#[test]
fn colours_on_dark_and_light_are_those_in_the_file() {
    let stage = Stage::new("");
    let mut drawn = String::new();
    for (at, dark) in [
        (0, true),
        (0, false),
        (2, true),
        (3, true),
        (6, true),
        (8, true),
    ] {
        let (name, set) = SCENES[at];
        let mut screen = screen(&stage);
        screen.theme = Theme::new(dark, "");
        screen.size = tea::Size::new(100, 30);
        set(&mut screen);
        screen.redraw();
        let lines = frame::draw(&screen).lines.join("\n");
        let _ = writeln!(drawn, "== {name}, dark: {dark}\n{}", readable(&lines));
    }
    compare(&drawn, "colours.txt", include_str!("colours.txt"));
}
