// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The commands that ask: the agent, in the words it has for it, or `dot`,
//! whose answer is a page to read.

use super::act::EDIT;
use super::commands::{Command, KEYS, TABLE};
use super::menu::{Choice, Entry, Menu, Source};
use super::rich::shown_in_line;
use super::{Live, Message, NO_DOT, News, Screen};
use crate::conversation::Conversation;
use crate::decide;
use crate::provider::{Access, Progress};
use crate::threads::{Head, Item};
use petitcarnets as tea;
use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::{self, Write as _};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::process::Command as Program;

/// Where a fault of `dot ai` is reported.
const ISSUES: &str = "https://github.com/sebastienrousseau/dotfiles/issues";

/// The most threads that are searched for earlier messages.
const SEARCHED: usize = 20;

/// The most earlier messages that are offered.
const OFFERED: usize = 200;

impl Screen {
    pub(super) fn ask_for(&mut self, command: Command, words: &str) {
        match command {
            Command::Plan | Command::Init | Command::Simplify | Command::Review => {
                let text = told(command, &self.talk().head.agent, words);
                self.send(&text);
            }
            Command::Compact => self.compact(words),
            Command::Context => self.notice = self.how_full(),
            Command::Aside => {
                self.fork();
                self.live[self.at].talk.head.access = Access::Supervised;
                self.send(words);
            }
            Command::Branch => {
                self.fork();
                "A second thread from here. The first one goes on without it."
                    .clone_into(&mut self.notice);
            }
            Command::Rename if words.is_empty() => {
                self.menu = Some(Menu::new("Name", Source::Own, Vec::new()));
            }
            Command::Rename => self.rename(words.to_owned()),
            Command::Export => self.export(words),
            Command::Feedback => self.notice = format!("Say it at {ISSUES}"),
            Command::Help => self.show_page("Commands and keys", &help()),
            other => self.ask_dot(other),
        }
    }

    /// Shows what `dot` says to a command.
    fn ask_dot(&mut self, command: Command) {
        let words: &[&str] = match command {
            Command::Mcp => &["mcp", "list"],
            Command::Usage => &["ai", "cost", "show"],
            Command::Doctor => &["ai", "check"],
            _ => &["ai", "status"],
        };
        let title = format!("dot {}", words.join(" "));
        let mut program = Program::new(&self.world.program);
        program.args(words).current_dir(&self.world.folder);
        program
            .env("NO_COLOR", "1")
            .stdin(std::process::Stdio::null());
        self.notice = format!("Asking {title}…");
        self.apart(move || News::Page(title, answer_of(&mut program)));
    }

    /// Has the agent shorten what it remembers, in the way it has for it.
    fn compact(&mut self, words: &str) {
        let now = (self.world.now)();
        let live = &self.live[self.at];
        if live.talk.is_busy() || live.counting {
            "The agent works: stop it first, or wait.".clone_into(&mut self.notice);
            return;
        }
        if !self.may_begin() {
            return;
        }
        let live = &mut self.live[self.at];
        if let Some(steps) = live.talk.compact() {
            live.talk.head.updated = now;
            self.up = 0;
            self.begin(steps, now);
            self.keep(self.at);
        } else if live.talk.has("compact") {
            self.send(format!("/compact {words}").trim_end());
        } else {
            let agent = shown_in_line(&live.talk.head.agent);
            self.notice = format!("{agent} has no way to do this. /clear starts a new thread.");
        }
    }

    fn how_full(&self) -> String {
        match self.talk().context.filter(|c| c.1 > 0) {
            Some((used, size)) => format!(
                "The agent's memory is {}% full: {}k of {}k tokens.",
                decide::percent(used, size),
                used / 1000,
                size / 1000
            ),
            None => "The agent has not said yet how full its memory is.".to_owned(),
        }
    }

    /// Goes on from here in a second thread, which has all that was said.
    fn fork(&mut self) {
        let talk = self.talk();
        let head = Head {
            id: String::new(),
            session: String::new(),
            title: String::new(),
            pinned: false,
            settled: false,
            ..talk.head.clone()
        };
        let runs = |i: &Item| matches!(i, Item::Tool(t) if t.progress == Progress::Running);
        let items = talk.items.iter().filter(|i| !runs(i)).cloned().collect();
        let mut copy = Conversation::new(head, items);
        // None of it is in the new thread's file yet.
        copy.kept = 0;
        self.open_new(Live::new(copy));
    }

    /// Writes the thread to a file that is not there yet.
    fn export(&mut self, words: &str) {
        let head = &self.talk().head;
        let name = if words.is_empty() {
            format!("{}.md", slug(&head.title))
        } else {
            words.to_owned()
        };
        let path = Path::new(&head.folder).join(name);
        let written = write_new(&path, &as_markdown(&head.title, &self.talk().items));
        let path = path.to_string_lossy();
        self.notice = match written {
            Ok(()) => format!("Written to {path}"),
            Err(error) => format!("Not written to {path}: {error}"),
        };
    }

    pub(super) fn copy_answer(&mut self) -> tea::Cmd<Message> {
        let last = self.talk().items.iter().rev().find_map(|item| match item {
            Item::Agent(text) => Some(text.clone()),
            _ => None,
        });
        "Copied the last answer.".clone_into(&mut self.notice);
        tea::set_clipboard(&last.unwrap_or_default())
    }

    /// The person's messages, the latest first, here and in the project's
    /// latest threads.
    pub(super) fn history_menu(&self) -> Menu {
        let here = &self.talk().head;
        let of_project = |h: &&Head| h.folder == here.folder && h.id != here.id;
        let others = self.heads.iter().filter(of_project).take(SEARCHED);
        let others = others.flat_map(|h| self.world.store.items(&h.id).into_iter().rev());
        let mut said: Vec<String> = Vec::new();
        for item in self.talk().items.iter().rev().cloned().chain(others) {
            match item {
                Item::User(text) if !said.contains(&text) => said.push(text),
                _ => {}
            }
            if said.len() == OFFERED {
                break;
            }
        }
        let entries = said.into_iter().map(|text| {
            let line = text.lines().next().unwrap_or_default().to_owned();
            Entry::new(line, "", Choice::Write(text))
        });
        Menu::new("Earlier messages", Source::Own, entries.collect())
    }

    /// Opens what is written in the person's editor.
    pub(super) fn edit_message(&mut self) -> tea::Cmd<Message> {
        let name = format!("dot-ai-{}-{}.md", std::process::id(), self.ticks);
        let path = std::env::temp_dir().join(name);
        if let Err(error) = write_new(&path, &self.composer.value()) {
            self.notice = format!("The editor was not opened: {error}");
            return tea::Cmd::none();
        }
        let mut program = Program::new("sh");
        program.args(["-c", EDIT, "sh", &self.world.editor]);
        program.arg(&path);
        super::keys::lend(program, Message::Edited(path))
    }

    /// Takes what was written there.
    pub(super) fn edited(&mut self, path: &PathBuf) {
        match fs::read_to_string(path) {
            Ok(text) => self.composer.set_value(text.trim_end()),
            Err(error) => self.notice = format!("What you wrote cannot be read: {error}"),
        }
        let _ = fs::remove_file(path);
        self.focus_composer();
    }
}

/// The message that has `agent` do `command`: its own word where it has one.
fn told(command: Command, agent: &str, words: &str) -> String {
    let own = agent == "claude";
    let text = match command {
        Command::Init if own => "/init",
        Command::Init => {
            "Look at this project and write an AGENTS.md for coding agents: what it is, how to \
             build and test it, and the rules it follows. Improve the file if there is one."
        }
        Command::Review if own => "/review",
        Command::Review => {
            "Review the changes in this project that are not committed yet, or else those of this \
             branch. Change nothing. Name each fault, the worst first, with the file and the \
             line, what goes wrong and when; also what an attacker could use."
        }
        Command::Simplify if own => "/simplify",
        Command::Simplify => {
            "Look at the files changed last. Make them simpler without changing what they do: \
             reuse what is there, remove what is not needed, and run the tests."
        }
        _ => "Make a plan for this and change nothing until I agree.",
    };
    format!("{text} {words}").trim_end().to_owned()
}

/// What a program says, or why it says nothing.
fn answer_of(program: &mut Program) -> String {
    if program.get_program().is_empty() {
        return NO_DOT.to_owned();
    }
    let said = match program.output() {
        Ok(out) if out.stdout.is_empty() => out.stderr,
        Ok(out) => out.stdout,
        Err(error) => return format!("It did not start: {error}"),
    };
    let said = String::from_utf8_lossy(&said).into_owned();
    if said.trim().is_empty() {
        return "There is nothing to show.".to_owned();
    }
    said
}

fn help() -> String {
    let mut text = String::new();
    for row in &TABLE {
        let _ = writeln!(text, "/{:<13}{:<42}{}", row.name, row.says, row.key);
    }
    text.push('\n');
    for (key, says) in KEYS {
        let _ = writeln!(text, "{key:<14}{says}");
    }
    text
}

/// A file of the person's alone; one that is there is left as it is.
fn write_new(path: &Path, text: &str) -> io::Result<()> {
    let mut options = OpenOptions::new();
    let mut file = options
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(path)?;
    file.write_all(text.as_bytes())
}

/// A name for a file from a title: its first letters and digits.
fn slug(title: &str) -> String {
    let words = title.split(|c: char| !c.is_alphanumeric());
    let words: Vec<String> = words
        .filter(|w| !w.is_empty())
        .take(6)
        .map(str::to_lowercase)
        .collect();
    if words.is_empty() {
        return "thread".to_owned();
    }
    words.join("-")
}

fn as_markdown(title: &str, items: &[Item]) -> String {
    let mut text = format!("# {title}\n");
    for item in items {
        let _ = match item {
            Item::User(said) => write!(text, "\n## You\n\n{said}\n"),
            Item::Agent(said) => write!(text, "\n## Agent\n\n{said}\n"),
            Item::Tool(tool) => write!(text, "\n- `{}`\n", tool.title),
            Item::Note(note) => write!(text, "\n> {note}\n"),
            Item::Thought(_) | Item::Changes(..) | Item::Worked(_) => Ok(()),
        };
    }
    text
}
