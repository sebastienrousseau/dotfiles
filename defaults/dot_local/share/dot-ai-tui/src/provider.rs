// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The agents, all alike: what each one says becomes [`Event`]s, and what the
//! person asks becomes the lines that agent reads.
//!
//! A [`Wire`] translates one protocol and starts nothing, so that a test
//! gives it lines and reads what comes out. The process is `process.rs`'s.

pub mod acp;
pub mod claude;
pub mod codex;
pub mod text;

use crate::decide;
use crate::json::Value;

/// What an agent may do without asking.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
#[repr(u8)]
pub enum Access {
    /// It asks before each change and command.
    #[default]
    Supervised = decide::SUPERVISED,
    /// It edits files, and asks before the rest.
    Edits = decide::EDITS,
    /// The agent's own reviewer decides what needs asking.
    Auto = decide::AUTO,
    /// It asks nothing. dot's sandbox still holds it.
    Full = decide::FULL,
}

impl Access {
    /// All, from the most careful on.
    pub const ALL: [Self; 4] = [Self::Supervised, Self::Edits, Self::Auto, Self::Full];

    /// The word it is kept as.
    #[must_use]
    pub fn word(self) -> &'static str {
        match self {
            Self::Supervised => "supervised",
            Self::Edits => "edits",
            Self::Auto => "auto",
            Self::Full => "full",
        }
    }

    /// The access of that word. A word nobody wrote is the careful one.
    #[must_use]
    pub fn from_word(word: &str) -> Self {
        Self::ALL
            .into_iter()
            .find(|a| a.word() == word)
            .unwrap_or_default()
    }

    /// The access that a thread's file gives with that word.
    #[must_use]
    pub fn from_disk(word: &str) -> Self {
        let number = decide::access_from_disk(Self::from_word(word) as u8);
        let mut all = Self::ALL.into_iter();
        all.find(|a| *a as u8 == number).unwrap_or_default()
    }

    /// What the person reads.
    #[must_use]
    pub fn label(self) -> &'static str {
        match self {
            Self::Supervised => "Supervised",
            Self::Edits => "Auto-accept edits",
            Self::Auto => "Auto",
            Self::Full => "Full access",
        }
    }
}

/// What a tool call does, for its sign and for what may pass unasked.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Kind {
    /// Reads or searches files.
    Read = decide::READ,
    /// Changes files.
    Edit = decide::EDIT,
    /// Runs a command.
    Run = decide::RUN,
    /// Reaches the network.
    Fetch = decide::FETCH,
    /// Anything else.
    Other = decide::OTHER,
}

/// How far a tool call is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Progress {
    /// It is working.
    Running,
    /// It has ended well.
    Done,
    /// It has ended badly, or was refused.
    Failed,
}

/// One use of a tool. A later one with the same id takes its place; where it
/// says nothing, the earlier words stay.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Tool {
    /// The agent's name for this call.
    pub id: String,
    /// What it does.
    pub kind: Kind,
    /// One line: the command, or the file.
    pub title: String,
    /// What came out.
    pub output: String,
    /// How far it is.
    pub progress: Progress,
}

/// A question the agent waits on.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Question {
    /// To answer it by.
    pub id: String,
    /// What it wants to do.
    pub kind: Kind,
    /// One line: the command, or the file.
    pub title: String,
    /// The whole of it: the command, the reason, the change.
    pub detail: String,
    /// Whether it may be allowed for the rest of the session.
    pub lasting: bool,
}

impl Question {
    /// All there is to read before answering: the title too, where the detail
    /// does not say it, such as the name of a tool.
    #[must_use]
    pub fn text(&self) -> String {
        let title = self.title.trim_end_matches('…');
        if self.detail.contains(title) {
            self.detail.clone()
        } else {
            format!("{}\n{}", self.title, self.detail)
                .trim_end()
                .to_owned()
        }
    }
}

/// The person's answer.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum Answer {
    /// This time.
    Once = decide::ONCE,
    /// For the rest of the session.
    Session = decide::SESSION,
    /// No.
    Decline = decide::DECLINE,
}

impl Answer {
    /// The answer of that number, if it is one.
    #[must_use]
    pub fn from_number(number: u8) -> Option<Self> {
        let mut all = [Self::Once, Self::Session, Self::Decline].into_iter();
        all.find(|answer| *answer as u8 == number)
    }
}

/// A model on offer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Model {
    /// What the agent calls it.
    pub id: String,
    /// What the person reads.
    pub name: String,
}

/// A command that the agent has of its own.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Own {
    /// What is typed after `/`.
    pub name: String,
    /// What the agent says it does.
    pub says: String,
}

/// The commands in a list of an agent.
fn own_commands(list: &Value) -> Vec<Own> {
    let read = |c: &Value| Own {
        name: c.get("name").as_str().to_lowercase(),
        says: first_line(c.get("description").as_str(), 80),
    };
    let named = |c: &Own| !c.name.is_empty() && !c.name.contains(char::is_whitespace);
    list.items().iter().map(read).filter(named).collect()
}

/// How a turn ended.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Outcome {
    /// The agent has said all it had to.
    Finished,
    /// The person stopped it.
    Stopped,
    /// It could not go on, and why.
    Failed(String),
}

/// What an agent has done.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Event {
    /// The session, to go on with it another day.
    Session(String),
    /// The models on offer.
    Models(Vec<Model>),
    /// The model in use.
    Model(String),
    /// The commands it has of its own.
    Commands(Vec<Own>),
    /// More of its answer.
    Text(String),
    /// More of its thinking.
    Thought(String),
    /// A tool call, new or further on.
    Tool(Tool),
    /// It waits for an answer.
    Ask(Question),
    /// It no longer waits for that one.
    Withdrawn(String),
    /// Tokens in use, and how many fit.
    Context(u64, u64),
    /// The turn is over.
    Done(Outcome),
}

/// What comes of a line read or a wish of the person: news, and lines for the
/// agent.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Reply {
    /// The news, in order.
    pub events: Vec<Event>,
    /// The lines to write to the agent, in order.
    pub lines: Vec<String>,
}

impl Reply {
    fn event(&mut self, event: Event) {
        self.events.push(event);
    }

    fn line(&mut self, value: &Value) {
        self.lines.push(value.to_string());
    }
}

/// How a session is begun.
#[derive(Debug, Clone, Default)]
pub struct Setup {
    /// The folder the agent works in.
    pub folder: String,
    /// The model, or "" for the agent's own choice.
    pub model: String,
    /// What it may do unasked.
    pub access: Access,
    /// The session to go on with, or "".
    pub session: String,
}

/// One protocol.
pub trait Wire: Send {
    /// The words after `dot ai start`: the agent and its options.
    fn command(&self) -> Vec<String>;
    /// The first lines, before anybody has asked for anything.
    fn greet(&mut self) -> Reply;
    /// What a line from the agent means. A line that is not of the protocol
    /// means nothing.
    fn read(&mut self, line: &str) -> Reply;
    /// The person's message: the start of a turn or, while one runs, more for
    /// it.
    fn prompt(&mut self, text: &str) -> Reply;
    /// The person's answer to a question.
    fn answer(&mut self, id: &str, answer: Answer) -> Reply;
    /// The person wants the turn to stop.
    fn stop(&mut self) -> Reply;
    /// Shortens what the agent remembers; no line where the protocol has no
    /// word for it.
    fn compact(&mut self) -> Reply {
        Reply::default()
    }
    /// Whether a message during a turn reaches it, or has to wait for its end.
    fn steers(&self) -> bool {
        false
    }
}

/// How an agent is spoken to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Protocol {
    /// Claude Code's stream of JSON.
    Claude,
    /// Codex's app server.
    Codex,
    /// The Agent Client Protocol, with the words that turn it on.
    Acp(&'static [&'static str]),
    /// One run for each message, whose output is the answer.
    Text,
}

/// How `agent`, a name of the roster, is spoken to. An agent this does not
/// know still works, as text.
#[must_use]
pub fn protocol(agent: &str) -> Protocol {
    match agent {
        "claude" => Protocol::Claude,
        "codex" => Protocol::Codex,
        "goose" | "kimi" | "agy" | "opencode" => Protocol::Acp(&["acp"]),
        "copilot" | "qwen" => Protocol::Acp(&["--acp"]),
        _ => Protocol::Text,
    }
}

/// The wire for `agent`.
#[must_use]
pub fn wire(agent: &str, setup: Setup) -> Box<dyn Wire> {
    match protocol(agent) {
        Protocol::Claude => Box::new(claude::Claude::new(setup)),
        Protocol::Codex => Box::new(codex::Codex::new(setup)),
        Protocol::Acp(words) => Box::new(acp::Acp::new(agent, words, setup)),
        Protocol::Text => Box::new(text::Text::new(agent)),
    }
}

/// What `agent` can be told about asking.
#[must_use]
pub fn accesses(agent: &str) -> &'static [Access] {
    match protocol(agent) {
        Protocol::Claude | Protocol::Codex => &Access::ALL,
        Protocol::Acp(_) => &[Access::Supervised, Access::Edits, Access::Full],
        Protocol::Text => &[],
    }
}

/// `text` as one line of at most `most` characters.
fn first_line(text: &str, most: usize) -> String {
    let mut lines = text.lines().map(str::trim).filter(|l| !l.is_empty());
    let line = lines.next().unwrap_or_default();
    let more = lines.next().is_some() || line.chars().count() > most;
    let mut out: String = line.chars().take(most).collect();
    if more {
        out.push('…');
    }
    out
}

/// The text in a list of content blocks, or the string itself.
fn text_of(content: &Value) -> String {
    if let Value::String(s) = content {
        return s.clone();
    }
    let texts: Vec<&str> = content
        .items()
        .iter()
        .map(|b| {
            if b.get("text").is_null() {
                b.at("content.text")
            } else {
                b.get("text")
            }
            .as_str()
        })
        .filter(|t| !t.is_empty())
        .collect();
    texts.join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_unknown_access_word_is_the_careful_one() {
        for a in Access::ALL {
            assert_eq!(Access::from_word(a.word()), a);
            assert_ne!(a.label(), "");
        }
        assert_eq!(Access::from_word("root"), Access::Supervised);
    }

    #[test]
    fn each_choice_has_the_number_it_is_decided_by() {
        let access = [
            Access::Supervised,
            Access::Edits,
            Access::Auto,
            Access::Full,
        ];
        assert_eq!(access.map(|a| a as u8), [0, 1, 2, 3]);
        assert_eq!(access, Access::ALL);
        let kinds = [Kind::Read, Kind::Edit, Kind::Run, Kind::Fetch, Kind::Other];
        assert_eq!(kinds.map(|k| k as u8), [0, 1, 2, 3, 4]);
        let answers = [0, 1, 2, 3, 4].map(Answer::from_number);
        assert_eq!(
            answers,
            [
                None,
                Some(Answer::Once),
                Some(Answer::Session),
                Some(Answer::Decline),
                None
            ]
        );
        for access in Access::ALL {
            let kept = Access::from_disk(access.word());
            assert_eq!(kept == access, access != Access::Full);
        }
    }

    #[test]
    fn every_agent_has_a_wire_that_starts_it_by_name() {
        for agent in [
            "claude",
            "codex",
            "goose",
            "copilot",
            "aider",
            "one-not-known",
        ] {
            assert_eq!(wire(agent, Setup::default()).command()[0], agent);
        }
        for (agent, word) in [
            ("goose", "acp"),
            ("kimi", "acp"),
            ("agy", "acp"),
            ("opencode", "acp"),
            ("copilot", "--acp"),
            ("qwen", "--acp"),
        ] {
            let command = wire(agent, Setup::default()).command();
            assert_eq!(command, [agent, word]);
        }
        assert_eq!(accesses("claude").len(), 4);
        assert!(!accesses("kimi").contains(&Access::Auto));
        assert_eq!(accesses("aider"), &[]);
    }

    #[test]
    fn an_agent_without_a_protocol_only_prints_its_answer() {
        let mut aider = wire("aider", Setup::default());
        let said = |text: &str| Reply {
            events: vec![Event::Text(text.to_owned())],
            lines: Vec::new(),
        };
        assert_eq!(aider.read("{}"), said("{}\n"));
        // Nothing is written to it: it reads its message from its words.
        for reply in [
            aider.greet(),
            aider.prompt("hi"),
            aider.answer("q", Answer::Once),
            aider.stop(),
        ] {
            assert_eq!(reply, Reply::default());
        }
        assert!(!aider.steers());
    }

    #[test]
    fn a_question_says_its_title_once() {
        let text = |title: &str, detail: &str| {
            let (id, kind) = (String::new(), Kind::Other);
            let (title, detail) = (title.to_owned(), detail.to_owned());
            let lasting = false;
            Question {
                id,
                kind,
                title,
                detail,
                lasting,
            }
            .text()
        };
        assert_eq!(text("ls", "command: ls"), "command: ls");
        assert_eq!(text("a…", "command: a\nb"), "command: a\nb");
        assert_eq!(text("pay", "amount: 5"), "pay\namount: 5");
        assert_eq!(text("pay", ""), "pay");
    }

    #[test]
    fn a_long_title_is_cut_to_one_line() {
        assert_eq!(first_line("\n  ls -la  \n", 20), "ls -la");
        assert_eq!(first_line("a\nb", 20), "a…");
        assert_eq!(first_line("abcdef", 3), "abc…");
        assert_eq!(first_line("abc", 3), "abc");
        assert_eq!(first_line("", 3), "");
    }
}
