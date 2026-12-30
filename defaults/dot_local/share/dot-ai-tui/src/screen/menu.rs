// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A list to choose from, made smaller by typing: commands, agents, models,
//! files and skills.

use super::commands::{Command, TABLE};
use super::phone::Way;
use super::{Screen, What};
use crate::decide::first_shown;
use crate::limit::Amounts;
use crate::provider::{Access, accesses};
use std::borrow::Cow;

/// The most entries shown at once.
pub(super) const SHOWN: usize = 10;

/// What an entry does.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum Choice {
    Command(Command),
    Agent(String),
    Model(String),
    Access(Access),
    /// Puts text in the place of the word that opened the menu.
    Insert(String),
    /// Names the thread.
    Name(String),
    /// Goes on from a phone.
    Phone(Way),
    /// Limits what the thread may use.
    Limit(Amounts),
    /// Asks what goes back to before an item.
    Rewind(usize),
    /// Goes back there.
    GoBack(usize, What),
    /// Writes this in the box.
    Write(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct Entry {
    pub label: String,
    /// The words it is found by, whole or begun, where only those count.
    pub names: Vec<String>,
    /// What it does, beside its label.
    pub says: String,
    /// What stands at its right: a key, or what it means.
    pub detail: String,
    pub choice: Choice,
}

/// Where the words come from that make the list smaller.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Source {
    /// Typed into the menu.
    Own,
    /// The word in the composer after this sign.
    Word(char),
}

pub(super) struct Menu {
    pub title: Cow<'static, str>,
    pub source: Source,
    pub typed: String,
    pub row: usize,
    entries: Vec<Entry>,
}

impl Menu {
    pub fn new(title: impl Into<Cow<'static, str>>, source: Source, entries: Vec<Entry>) -> Self {
        Self {
            title: title.into(),
            source,
            typed: String::new(),
            row: 0,
            entries,
        }
    }

    /// The entries that hold each word typed, those that begin with it first.
    /// A command is found by its names alone: Enter must never do one that a
    /// message happened to have a word of.
    pub fn found(&self) -> Vec<&Entry> {
        let typed = self.typed.to_lowercase();
        if self.source == Source::Word('/') {
            return self.named(&typed);
        }
        let words: Vec<&str> = typed.split_whitespace().collect();
        let holds = |e: &&Entry| {
            let text = format!("{} {}", e.label, e.detail).to_lowercase();
            words.iter().all(|w| text.contains(w))
        };
        let mut found: Vec<&Entry> = self.entries.iter().filter(holds).collect();
        if let Some(first) = words.first() {
            let begins = |e: &&Entry| {
                let label = e.label.to_lowercase();
                let name = label.rsplit('/').next().unwrap_or_default();
                !(label.starts_with(first) || name.starts_with(first))
            };
            found.sort_by_key(begins);
        }
        found
    }

    /// The entries with a name that begins so; first the one it names whole,
    /// then those whose first name does.
    fn named(&self, typed: &str) -> Vec<&Entry> {
        let begins = |e: &&Entry| e.names.iter().any(|n| n.starts_with(typed));
        let mut found: Vec<&Entry> = self.entries.iter().filter(begins).collect();
        found.sort_by_key(|e| {
            let whole = e.names.iter().any(|n| n == typed);
            (!whole, !e.names[0].starts_with(typed))
        });
        found
    }

    pub fn chosen(&self) -> Option<Choice> {
        self.found().get(self.row).map(|e| e.choice.clone())
    }

    /// The first entry shown, so that the chosen one is.
    pub fn first(&self, rows: usize) -> usize {
        first_shown(self.row, rows)
    }

    pub fn move_by(&mut self, by: isize) {
        let last = self.found().len().saturating_sub(1);
        self.row = self.row.saturating_add_signed(by).min(last);
    }

    pub fn narrow(&mut self, typed: &str) {
        if self.typed != typed {
            typed.clone_into(&mut self.typed);
            self.row = 0;
        }
    }
}

impl Entry {
    pub fn new(label: impl Into<String>, detail: impl Into<String>, choice: Choice) -> Self {
        Self {
            label: label.into(),
            names: Vec::new(),
            says: String::new(),
            detail: detail.into(),
            choice,
        }
    }

    /// A command: `/name`, what it does, and its key.
    fn command(names: Vec<String>, says: &str, detail: &str, choice: Choice) -> Self {
        Self {
            says: says.to_owned(),
            ..Self::new(format!("/{}", names[0]), detail, choice)
        }
        .found_by(names)
    }

    fn found_by(self, names: Vec<String>) -> Self {
        Self { names, ..self }
    }
}

impl Screen {
    /// The commands of `dot ai`, then those the agent has of its own.
    pub(super) fn command_menu(&self) -> Menu {
        let rows = TABLE.iter().filter(|row| self.offers(row.command));
        let entries = rows.map(|row| {
            let names = std::iter::once(&row.name).chain(row.others);
            let names = names.map(|n| (*n).to_owned()).collect();
            Entry::command(names, row.says, row.key, Choice::Command(row.command))
        });
        let agent = &self.talk().head.agent;
        let own = self.talk().commands.iter();
        let own = own.filter(|c| Command::named(&c.name).is_none()).map(|c| {
            let insert = Choice::Insert(format!("/{}", c.name));
            Entry::command(vec![c.name.clone()], &c.says, agent, insert)
        });
        let entries = entries.chain(own).collect();
        Menu::new("Commands", Source::Word('/'), entries)
    }

    pub(super) fn agent_menu(&self) -> Menu {
        let now = &self.talk().head.agent;
        let detail = |name: &String| if name == now { "in use" } else { "" };
        let agents = self.world.agents.iter();
        let entries =
            agents.map(|a| Entry::new(&a.title, detail(&a.name), Choice::Agent(a.name.clone())));
        Menu::new("Agent", Source::Own, entries.collect())
    }

    /// The models: the agent has said them, or the name can be typed.
    pub(super) fn model_menu(&self) -> Menu {
        let talk = self.talk();
        let own = Entry::new("The agent's own choice", "", Choice::Model(String::new()));
        let model = |m: &crate::provider::Model| {
            let detail = if m.id == talk.head.model {
                "in use"
            } else {
                &m.id
            };
            Entry::new(&m.name, detail, Choice::Model(m.id.clone()))
        };
        let entries = std::iter::once(own).chain(talk.models.iter().map(model));
        Menu::new("Model", Source::Own, entries.collect())
    }

    pub(super) fn access_menu(&self) -> Menu {
        let means = |access| match access {
            Access::Supervised => "asks before changes and commands",
            Access::Edits => "edits files, asks before the rest",
            Access::Auto => "the agent's reviewer decides what to ask",
            Access::Full => "asks nothing; the sandbox still holds it",
        };
        let all = accesses(&self.talk().head.agent).iter();
        let entries = all.map(|a| Entry::new(a.label(), means(*a), Choice::Access(*a)));
        Menu::new("Access", Source::Own, entries.collect())
    }

    /// Opens, narrows or closes the menu that the composer's last word asks
    /// for: `/` at the start, `@` and `$` before any word.
    pub(super) fn follow_word(&mut self) {
        if self.menu.as_ref().is_some_and(|m| m.source == Source::Own) {
            return;
        }
        let text = self.composer.value();
        let word = text
            .rsplit([' ', '\n'])
            .next()
            .unwrap_or_default()
            .to_owned();
        let sign = word.chars().next().filter(|c| match c {
            '/' => text == word,
            '@' | '$' => true,
            _ => false,
        });
        let Some(sign) = sign else {
            self.menu = None;
            return;
        };
        let open = self.menu.take();
        let same = open.filter(|menu| menu.source == Source::Word(sign));
        let mut menu = same.unwrap_or_else(|| self.word_menu(sign));
        menu.narrow(&word[1..]);
        let is_kept = !menu.found().is_empty() || sign == '@';
        self.menu = is_kept.then_some(menu);
    }

    fn word_menu(&mut self, sign: char) -> Menu {
        let source = Source::Word(sign);
        match sign {
            '/' => self.command_menu(),
            '$' => {
                let skills = self.world.skills.iter();
                let insert = |s: &String| Entry::new(s, "", Choice::Insert(self.skill_word(s)));
                Menu::new("Skills", source, skills.map(insert).collect())
            }
            _ => {
                if self.files.is_empty() {
                    self.ask_files();
                }
                Menu::new("Files", source, self.file_entries())
            }
        }
    }

    fn file_entries(&self) -> Vec<Entry> {
        let insert = |f: &String| {
            Entry::new(
                super::rich::shown_in_line(f),
                "",
                Choice::Insert(format!("@{f}")),
            )
        };
        self.files.iter().map(insert).collect()
    }

    /// The files have come: they go into the menu that waits for them.
    pub(super) fn fill_files(&mut self) {
        let entries = self.file_entries();
        if let Some(menu) = self.menu.as_mut().filter(|m| m.source == Source::Word('@')) {
            menu.entries = entries;
        }
    }

    /// How the agent of this thread is told to use a skill.
    fn skill_word(&self, skill: &str) -> String {
        match self.talk().head.agent.as_str() {
            "claude" => format!("/{skill}"),
            "codex" => format!("${skill}"),
            _ => format!("(use the skill {skill})"),
        }
    }

    /// Puts `text` in the place of the composer's last word.
    pub(super) fn insert(&mut self, text: &str) {
        let written = self.composer.value();
        let from = written.rfind([' ', '\n']).map_or(0, |at| at + 1);
        self.composer
            .set_value(&format!("{}{text} ", &written[..from]));
        self.composer.move_to_end();
    }
}
