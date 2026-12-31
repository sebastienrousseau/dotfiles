// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! One thread at work: the person's messages go in, the agent's events come
//! out as [`Item`]s. It knows no screen and starts no process: it says what
//! has to be done, as [`Step`]s.

use crate::decide;
use crate::provider::{
    Answer, Event, Model, Outcome, Own, Progress, Protocol, Question, Reply, Setup, Tool, Wire,
    protocol, wire,
};
use crate::threads::{Head, Item};
use std::collections::VecDeque;

mod limits;

/// The most of a conversation that a new agent is told, in bytes: more would
/// not fit in one argument of a program on Linux (128 KiB).
const HANDOVER: usize = 90_000;
/// The same for a small model, with room for its answer.
const HANDOVER_SMALL: usize = 6_000;

/// The most of a tool's output that is kept, in bytes.
const OUTPUT: usize = 20_000;

/// What has to be done outside.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Step {
    /// Start `dot` with these words, in the thread's folder; or this program,
    /// for Beonux's own AI.
    Start(Vec<String>),
    /// Write a line to it.
    Write(String),
    /// End it.
    End,
}

/// What a thread is doing.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
#[repr(u8)]
pub enum State {
    /// Nothing.
    #[default]
    Idle = decide::IDLE,
    /// The agent works.
    Working = decide::WORKING,
    /// The agent waits for an answer.
    Asking = decide::ASKING,
    /// The last turn failed.
    Failed = decide::FAILED,
}

impl State {
    /// All of them.
    pub const ALL: [Self; 4] = [Self::Idle, Self::Working, Self::Asking, Self::Failed];

    /// This state with so many questions left to answer.
    #[must_use]
    pub fn with_questions(self, left: usize) -> Self {
        let number = decide::state_with_questions(self as u8, left);
        let mut all = Self::ALL.into_iter();
        all.find(|state| *state as u8 == number).unwrap_or(self)
    }
}

/// A thread at work.
pub struct Conversation {
    /// Its line in the list.
    pub head: Head,
    /// What was said.
    pub items: Vec<Item>,
    /// What the agent waits for, the first asked first.
    pub questions: VecDeque<Question>,
    /// Messages for after this turn.
    pub queue: VecDeque<String>,
    /// The models on offer, once the agent has said them.
    pub models: Vec<Model>,
    /// The commands the agent has of its own.
    pub commands: Vec<Own>,
    /// Tokens in use, and how many fit.
    pub context: Option<(u64, u64)>,
    /// What it is doing.
    pub state: State,
    /// Whether the agent's cost can be told, once that is seen.
    priced: Option<bool>,
    /// How many items are on disk.
    pub kept: usize,
    wire: Option<Box<dyn Wire>>,
    /// Whether the agent that runs has named its session.
    known: bool,
    /// The first item of the turn.
    turn: usize,
}

impl Conversation {
    /// The thread of `head`, with what was said before.
    #[must_use]
    pub fn new(head: Head, items: Vec<Item>) -> Self {
        Self {
            head,
            kept: items.len(),
            turn: items.len(),
            items,
            questions: VecDeque::new(),
            queue: VecDeque::new(),
            models: Vec::new(),
            commands: Vec::new(),
            context: None,
            state: State::Idle,
            priced: None,
            wire: None,
            known: false,
        }
    }

    /// Whether a turn is running.
    #[must_use]
    pub fn is_busy(&self) -> bool {
        decide::is_busy(self.state as u8)
    }

    /// Whether a message now reaches the turn that runs.
    #[must_use]
    pub fn steers(&self) -> bool {
        self.is_busy() && self.wire.as_ref().is_some_and(|w| w.steers())
    }

    /// Whether the last turn has no end, though no agent works: the computer
    /// or the program went away during it.
    #[must_use]
    pub fn was_cut_off(&self) -> bool {
        let ends = |i: &Item| matches!(i, Item::Worked(_) | Item::Changes(..) | Item::Note(_));
        !self.is_busy() && self.items.last().is_some_and(|last| !ends(last))
    }

    /// The person's message. During a turn it steers, or waits in the queue
    /// when the agent cannot be steered.
    pub fn send(&mut self, text: &str) -> Vec<Step> {
        if self.is_busy() {
            return self.interject(text);
        }
        if self.head.title.is_empty() {
            self.head.title = title(text);
        }
        self.forget_options();
        if self.was_cut_off() {
            self.items.push(Item::Note(CUT_OFF.to_owned()));
        }
        let running = self.wire.is_some();
        // A new process that has a session to go on with knows the rest.
        let told = running || !self.head.session.is_empty() || self.items.is_empty();
        let prompt = if told {
            text.to_owned()
        } else {
            let most = match protocol(&self.head.agent) {
                Protocol::Beonux => HANDOVER_SMALL,
                _ => HANDOVER,
            };
            handover(&self.items, text, most)
        };
        self.items.push(Item::User(text.to_owned()));
        self.turn = self.items.len();
        self.state = State::Working;
        if running {
            return self.with_wire(|w| w.prompt(&prompt));
        }
        self.start(&prompt)
    }

    /// Whether the agent has a command of its own by this name. Claude Code
    /// names its commands once it runs, and has these always.
    #[must_use]
    pub fn has(&self, command: &str) -> bool {
        let is_claude = protocol(&self.head.agent) == Protocol::Claude;
        is_claude || self.commands.iter().any(|c| c.name == command)
    }

    /// Has the agent shorten what it remembers: a turn like any other. `None`
    /// where its protocol has no word for it, or nothing runs.
    pub fn compact(&mut self) -> Option<Vec<Step>> {
        let steps = self.with_wire(|w| w.compact());
        if steps.is_empty() {
            return None;
        }
        self.items.push(Item::User("/compact".to_owned()));
        self.turn = self.items.len();
        self.state = State::Working;
        Some(steps)
    }

    /// A message while the agent works: it takes it at once, or it waits.
    fn interject(&mut self, text: &str) -> Vec<Step> {
        if !self.steers() {
            self.queue.push_back(text.to_owned());
            return Vec::new();
        }
        self.items.push(Item::User(text.to_owned()));
        self.with_wire(|w| w.prompt(text))
    }

    /// The session and the model come from a file or from an agent, and
    /// become words of a command: an option there could switch the questions
    /// off.
    fn forget_options(&mut self) {
        for word in [&mut self.head.session, &mut self.head.model] {
            if word.starts_with('-') {
                word.clear();
            }
        }
    }

    fn start(&mut self, prompt: &str) -> Vec<Step> {
        self.known = false;
        let agent = self.head.agent.clone();
        if protocol(&agent) == Protocol::Text {
            let words = ["ai", "run", &agent, prompt];
            self.wire = Some(wire(&agent, Setup::default()));
            return vec![Step::Start(words.map(str::to_owned).to_vec())];
        }
        let wire = wire(
            &agent,
            Setup {
                folder: self.head.folder.clone(),
                model: self.head.model.clone(),
                access: self.head.access,
                session: self.head.session.clone(),
            },
        );
        // Beonux's AI is no agent: it can do nothing, and the sandbox of the
        // agents would hide its socket.
        let start: &[&str] = match protocol(&agent) {
            Protocol::Beonux => &[],
            _ => &["ai", "start"],
        };
        let mut words: Vec<String> = start.iter().map(|w| (*w).to_owned()).collect();
        words.extend(wire.command());
        self.wire = Some(wire);
        let mut steps = vec![Step::Start(words)];
        steps.extend(self.with_wire(|w| w.greet()));
        steps.extend(self.with_wire(|w| w.prompt(prompt)));
        steps
    }

    /// The person's answer to the first question.
    pub fn answer(&mut self, answer: Answer) -> Vec<Step> {
        let Some(question) = self.questions.pop_front() else {
            return Vec::new();
        };
        if answer == Answer::Decline {
            self.items
                .push(Item::Note(format!("Declined: {}", question.title)));
        }
        self.state = self.state.with_questions(self.questions.len());
        self.with_wire(|w| w.answer(&question.id, answer))
    }

    /// Stops the turn. The queue goes back to the person: nothing more runs
    /// that they did not see.
    pub fn stop(&mut self) -> Vec<Step> {
        if !self.is_busy() {
            return Vec::new();
        }
        self.questions.clear();
        if protocol(&self.head.agent) == Protocol::Text {
            self.end_turn(Outcome::Stopped);
            self.wire = None;
            return vec![Step::End];
        }
        self.state = State::Working;
        self.with_wire(|w| w.stop())
    }

    /// Ends the process: what follows is started anew, with the agent, model
    /// and access of the head.
    pub fn close(&mut self) -> Vec<Step> {
        if self.wire.take().is_none() {
            return Vec::new();
        }
        if self.is_busy() {
            self.end_turn(Outcome::Stopped);
        }
        vec![Step::End]
    }

    /// Goes on with another agent, which is told what was said so far.
    pub fn change_agent(&mut self, agent: &str) -> Vec<Step> {
        if agent == self.head.agent {
            return Vec::new();
        }
        let steps = self.close();
        agent.clone_into(&mut self.head.agent);
        self.head.model.clear();
        self.head.session.clear();
        self.models.clear();
        self.commands.clear();
        self.context = None;
        self.priced = None;
        if !self.items.is_empty() {
            self.items.push(Item::Note(format!("Now with {agent}")));
        }
        steps
    }

    /// A line of the process.
    pub fn read(&mut self, line: &str) -> Vec<Step> {
        self.with_wire(|w| w.read(line))
    }

    /// The process is gone; `why`, when it did not end well.
    pub fn ended(&mut self, why: Option<String>) {
        let text = protocol(&self.head.agent) == Protocol::Text;
        self.wire = None;
        if self.is_busy() {
            self.end_turn(match why {
                None if text => Outcome::Finished,
                None => Outcome::Failed("The agent ended before it answered.".to_owned()),
                Some(why) => Outcome::Failed(why),
            });
        }
    }

    /// The items that will not change again, from the first not on disk.
    #[must_use]
    pub fn settled_items(&self) -> &[Item] {
        let new = &self.items[self.kept..];
        if !self.is_busy() {
            return new;
        }
        // The last one may still grow, unless the person wrote it.
        let running = |i: &Item| matches!(i, Item::Tool(t) if t.progress == Progress::Running);
        let grows = !matches!(new.last(), Some(Item::User(_)));
        let last = new.len().saturating_sub(usize::from(grows));
        &new[..new.iter().position(running).unwrap_or(last).min(last)]
    }

    fn with_wire(&mut self, act: impl FnOnce(&mut dyn Wire) -> Reply) -> Vec<Step> {
        let Some(wire) = &mut self.wire else {
            return Vec::new();
        };
        let reply = act(wire.as_mut());
        for event in reply.events {
            self.apply(event);
        }
        reply.lines.into_iter().map(Step::Write).collect()
    }

    /// Adds to what was said last, when it is of the same kind.
    fn say(&mut self, more: String, is_thought: bool) {
        match self.items.last_mut() {
            Some(Item::Agent(text)) if !is_thought => text.push_str(&more),
            Some(Item::Thought(text)) if is_thought => text.push_str(&more),
            _ if is_thought => self.items.push(Item::Thought(more)),
            _ => self.items.push(Item::Agent(more)),
        }
    }

    fn ask(&mut self, question: Question) {
        self.questions.retain(|q| q.id != question.id);
        self.questions.push_back(question);
        self.state = State::Asking;
    }

    fn apply(&mut self, event: Event) {
        let is_thought = matches!(event, Event::Thought(_));
        match event {
            Event::Session(id) => {
                self.head.session = id;
                self.known = true;
            }
            Event::Models(models) => self.models = models,
            Event::Commands(commands) => self.commands = commands,
            Event::Model(model) => self.head.model = model,
            Event::Context(used, size) => self.context = Some((used, size)),
            Event::Text(more) | Event::Thought(more) => self.say(more, is_thought),
            Event::Tool(tool) => self.tool(tool),
            Event::Ask(question) => self.ask(question),
            Event::Withdrawn(id) => {
                self.questions.retain(|q| q.id != id);
                self.state = self.state.with_questions(self.questions.len());
            }
            Event::Spent(more) => {
                self.head.used.money += more.unwrap_or_default();
                self.priced = Some(more.is_some());
            }
            Event::Note(text) => self.items.push(Item::Note(text)),
            Event::Done(outcome) => self.end_turn(outcome),
        }
    }

    fn tool(&mut self, mut new: Tool) {
        new.output = tail(new.output, OUTPUT);
        let turn = self.turn.min(self.items.len());
        let old = self.items[turn..]
            .iter_mut()
            .rev()
            .find_map(|item| match item {
                Item::Tool(tool) if tool.id == new.id => Some(tool),
                _ => None,
            });
        let Some(old) = old else {
            self.head.used.steps += 1;
            return self.items.push(Item::Tool(new));
        };
        old.progress = new.progress;
        if !new.title.is_empty() {
            old.title = new.title;
        }
        if !new.output.is_empty() {
            old.output = new.output;
        }
    }

    fn end_turn(&mut self, outcome: Outcome) {
        if !self.is_busy() && !matches!(outcome, Outcome::Failed(_)) {
            return;
        }
        // What had not ended when the turn did, never will.
        for item in &mut self.items[self.turn..] {
            match item {
                Item::Tool(tool) if tool.progress == Progress::Running => {
                    tool.progress = Progress::Failed;
                }
                _ => {}
            }
        }
        self.questions.clear();
        self.state = State::Idle;
        // It had its turn to say what it cost.
        self.priced = Some(self.knows_its_cost());
        match outcome {
            Outcome::Finished => {}
            Outcome::Stopped => self.items.push(Item::Note("Stopped".to_owned())),
            Outcome::Failed(why) => {
                self.state = State::Failed;
                if !self.known {
                    // It may be one the agent has forgotten. Asked for again,
                    // it would fail each time.
                    self.head.session.clear();
                }
                self.items.push(Item::Note(why));
            }
        }
    }
}

/// A title from the first message: its first line, short.
fn title(text: &str) -> String {
    let line = text
        .lines()
        .map(str::trim)
        .find(|l| !l.is_empty())
        .unwrap_or_default();
    let mut out: String = line.chars().take(80).collect();
    if out.len() < line.len() {
        out.push('…');
    }
    out
}

/// Stands in the thread where a turn has no end, once it goes on.
const CUT_OFF: &str = "Cut off here";

/// The end of `text`, at most `most` bytes.
fn tail(text: String, most: usize) -> String {
    if text.len() <= most {
        return text;
    }
    let mut from = text.len() - most;
    while !text.is_char_boundary(from) {
        from += 1;
    }
    format!("…{}", &text[from..])
}

/// The message for an agent that was not there: what was said, its latest
/// part when it is long, and then the message.
fn handover(items: &[Item], text: &str, most: usize) -> String {
    let said = items.iter().filter_map(|item| match item {
        Item::User(t) => Some(format!("User: {t}")),
        Item::Agent(t) => Some(format!("Assistant: {t}")),
        Item::Note(t) if t == CUT_OFF => Some(format!("({t})")),
        _ => None,
    });
    let said = tail(
        said.collect::<Vec<_>>().join("\n\n"),
        most.saturating_sub(text.len()),
    );
    if said.is_empty() {
        return text.to_owned();
    }
    format!(
        "This conversation began before you came to it. What was said:\n\n{said}\n\nGo on from there. The user now says:\n\n{text}"
    )
}

#[cfg(test)]
mod tests;
