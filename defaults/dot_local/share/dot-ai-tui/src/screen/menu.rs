// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A list to choose from, made smaller by typing: commands, agents, models,
//! files and skills.

use super::Screen;
use super::commands::Command;
use crate::decide::first_shown;
use crate::provider::{Access, accesses};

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
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct Entry {
    pub label: String,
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
    pub title: &'static str,
    pub source: Source,
    pub typed: String,
    pub row: usize,
    entries: Vec<Entry>,
}

impl Menu {
    pub fn new(title: &'static str, source: Source, entries: Vec<Entry>) -> Self {
        Self {
            title,
            source,
            typed: String::new(),
            row: 0,
            entries,
        }
    }

    /// The entries that hold each word typed, those that begin with it first.
    pub fn found(&self) -> Vec<&Entry> {
        let typed = self.typed.to_lowercase();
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

fn entry(label: impl Into<String>, detail: impl Into<String>, choice: Choice) -> Entry {
    Entry {
        label: label.into(),
        detail: detail.into(),
        choice,
    }
}

impl Screen {
    pub(super) fn command_menu(&self, source: Source) -> Menu {
        let entries = Command::ALL.iter().filter(|c| self.offers(**c));
        let entries = entries.map(|c| entry(c.label(), c.key(), Choice::Command(*c)));
        Menu::new("Commands", source, entries.collect())
    }

    pub(super) fn agent_menu(&self) -> Menu {
        let now = &self.talk().head.agent;
        let detail = |name: &String| if name == now { "in use" } else { "" };
        let agents = self.world.agents.iter();
        let entries =
            agents.map(|a| entry(&a.title, detail(&a.name), Choice::Agent(a.name.clone())));
        Menu::new("Agent", Source::Own, entries.collect())
    }

    /// The models: the agent has said them, or the name can be typed.
    pub(super) fn model_menu(&self) -> Menu {
        let talk = self.talk();
        let own = entry("The agent's own choice", "", Choice::Model(String::new()));
        let model = |m: &crate::provider::Model| {
            let detail = if m.id == talk.head.model {
                "in use"
            } else {
                &m.id
            };
            entry(&m.name, detail, Choice::Model(m.id.clone()))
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
        let entries = all.map(|a| entry(a.label(), means(*a), Choice::Access(*a)));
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
        if self
            .menu
            .as_ref()
            .is_none_or(|m| m.source != Source::Word(sign))
        {
            self.menu = Some(self.word_menu(sign));
        }
        if let Some(menu) = &mut self.menu {
            menu.narrow(&word[1..]);
            if menu.found().is_empty() && sign != '@' {
                self.menu = None;
            }
        }
    }

    fn word_menu(&mut self, sign: char) -> Menu {
        let source = Source::Word(sign);
        match sign {
            '/' => self.command_menu(source),
            '$' => {
                let skills = self.world.skills.iter();
                let insert = |s: &String| entry(s, "", Choice::Insert(self.skill_word(s)));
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
            entry(
                super::rich::shown(f).replace('\n', " "),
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
