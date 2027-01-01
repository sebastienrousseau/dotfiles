// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The stand-in for `dot` and its agents, and the person's hands.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use crate::test_folder::Folder;
use petitcarnets::Key;
use petitcarnets::testing::TestProgram;
use std::fs;

/// A `dot` that acts as an agent: it answers with what the test says.
pub(super) struct Stage {
    pub(super) folder: Folder,
}

impl Stage {
    /// `script` is a shell script; it gets the words of `dot`.
    pub(super) fn new(script: &str) -> Self {
        let folder = Folder::new();
        fs::create_dir(folder.path.join("harbor")).unwrap();
        folder.program("dot", format!("#!/bin/sh\n{script}\n"));
        Self { folder }
    }

    pub(super) fn world(&self) -> World {
        let agent = |name: &str, title: &str| Agent {
            name: name.into(),
            title: title.into(),
        };
        World {
            program: self.folder.path.join("dot").to_string_lossy().into_owned(),
            itself: "true".into(),
            home: self.folder.path.join("home"),
            store: Store::new(self.folder.path.join("threads")),
            folder: self.folder.path.join("harbor"),
            agents: vec![
                agent("claude", "Claude Code"),
                agent("codex", "Codex CLI"),
                agent("aider", "Aider"),
            ],
            skills: vec!["review".into()],
            editor: "true".into(),
            stays_in: None,
            palette: String::new(),
            plain: true,
            still: false,
            board: Board {
                folder: self.folder.path.join("agents"),
                socket: None,
            },
            now: || 1_000_000,
        }
    }

    pub(super) fn open(&self, columns: u16, rows: u16) -> TestProgram<Screen> {
        let screen = Screen::new(self.world(), "");
        let link = screen.link();
        let test = TestProgram::new(screen, columns, rows);
        Screen::wake_with(&link, test.sender());
        test
    }

    pub(super) fn head(id: &str, title: &str, ago: u64) -> Head {
        Head {
            id: id.into(),
            title: title.into(),
            agent: "claude".into(),
            folder: "/w/harbor".into(),
            branch: "feat/offline-sync".into(),
            updated: 1_000_000 - ago,
            ..Head::default()
        }
    }
}

pub(super) fn text(test: &TestProgram<Screen>) -> String {
    test.screen().text()
}

/// Until the screen shows `what`: the agent is a real process, so real time
/// has to pass.
pub(super) fn wait(test: &mut TestProgram<Screen>, what: &str) {
    for _ in 0..4000 {
        if text(test).contains(what) {
            return;
        }
        std::thread::sleep(Duration::from_millis(5));
        test.advance(Duration::from_millis(5));
    }
    panic!("no {what:?} in:\n{}", text(test));
}

/// Speaks as Claude Code does. What the message says decides what it does.
pub(super) const AGENT: &str = r#"
[ "$2" = run ] && { echo "plain answer to $4"; exit 0; }
echo "$*" >> "$0.log"
say() { printf '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"%s"}}}\n' "$1"; }
end() { printf '{"type":"result","subtype":"success"}\n'; }
while read -r line; do
  case "$line" in
    *initialize*) echo '{"type":"control_response","response":{"response":{"models":[{"value":"big","displayName":"Big 9"}]}}}' ;;
    *interrupt*) end ;;
    *control_response*allow*) say "It ran."; end ;;
    *control_response*deny*) say "I leave it."; end ;;
    *'"user"'*ask*) echo '{"type":"control_request","request_id":"q","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"make install"},"permission_suggestions":[{"type":"x"}]}}' ;;
    *'"user"'*wait*) say "Working on it" ;;
    *'"user"'*die*) echo "out of credit" >&2; exit 1 ;;
    *'"user"'*) echo '{"type":"system","subtype":"init","session_id":"s1","model":"big"}'; echo changed > new.txt; say "Done **now**."; end ;;
  esac
done
"#;

pub(super) fn press(test: &mut TestProgram<Screen>, name: &str) {
    use petitcarnets::{KeyCode, KeyMod};
    let plain = [
        ("enter", KeyCode::Enter),
        ("esc", KeyCode::Esc),
        ("tab", KeyCode::Tab),
        ("up", KeyCode::Up),
        ("left", KeyCode::Left),
        ("right", KeyCode::Right),
        ("down", KeyCode::Down),
        ("pgup", KeyCode::PgUp),
        ("pgdown", KeyCode::PgDown),
        ("home", KeyCode::Home),
        ("end", KeyCode::End),
        ("backspace", KeyCode::Backspace),
    ];
    let (held, last) = name.rsplit_once('+').unwrap_or(("", name));
    let key = match plain.iter().find(|(name, _)| *name == last) {
        Some((_, code)) => Key::new(*code),
        None => Key::ctrl(last.chars().next().unwrap()),
    };
    let key = match held {
        "shift" => key.with_mods(KeyMod::SHIFT),
        "alt" => key.with_mods(KeyMod::ALT),
        _ => key,
    };
    test.press(key);
}

pub(super) fn send(test: &mut TestProgram<Screen>, message: &str) {
    test.type_text(message);
    press(test, "enter");
}

/// Clicks on the first place that shows `what`.
pub(super) fn click(test: &mut TestProgram<Screen>, what: &str) {
    click_with(test, 0, what);
}

/// The same with another button: 1 is the middle one, 2 the right one.
pub(super) fn click_with(test: &mut TestProgram<Screen>, button: u8, what: &str) {
    let picture = text(test);
    let found = picture
        .lines()
        .enumerate()
        .find_map(|(y, l)| Some((y, l.find(what)?, l)));
    let (y, at, line) = found.unwrap_or_else(|| panic!("no {what:?} in:\n{picture}"));
    let x = petitcarnets::style::width(&line[..at]);
    test.bytes(format!("\x1b[<{button};{};{}M", x + 1, y + 1));
}

pub(super) fn git(stage: &Stage) {
    let harbor = stage.folder.path.join("harbor");
    let run = std::process::Command::new("git")
        .arg("-C")
        .arg(harbor)
        .args(["init", "-q", "-b", "main"])
        .status();
    assert!(run.unwrap().success());
}

/// Lets time go by, enough for a letter to count as an answer.
pub(super) fn settle(test: &mut TestProgram<Screen>) {
    for _ in 0..10 {
        test.advance(Duration::from_millis(100));
    }
}

pub(super) fn shows(test: &TestProgram<Screen>, what: &str) {
    let picture = text(test);
    assert!(picture.contains(what), "no {what:?} in:\n{picture}");
}

pub(super) fn hides(test: &TestProgram<Screen>, what: &str) {
    let picture = text(test);
    assert!(!picture.contains(what), "{what:?} in:\n{picture}");
}

pub(super) fn command(test: &mut TestProgram<Screen>, name: &str) {
    test.type_text(&format!("/{name}"));
    press(test, "enter");
}

/// Until no agent works and the screen shows it.
pub(super) fn finish(test: &mut TestProgram<Screen>) {
    for _ in 0..4000 {
        if !test.model().live.iter().any(|l| l.talk.is_busy()) {
            // What is known may be a frame ahead of what is drawn.
            test.advance(Duration::from_millis(20));
            return;
        }
        std::thread::sleep(Duration::from_millis(5));
        test.advance(Duration::from_millis(5));
    }
    panic!("it still works:\n{}", text(test));
}
