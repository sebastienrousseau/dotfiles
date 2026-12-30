// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The agents at work, in the list: which come first, what each one does or
//! needs, and what the person does with them there.

use super::act::DELETE;
use super::menu::{Menu, Source};
use super::rich::shown_in_line;
use super::{Command, Focus, Live, Screen};
use crate::conversation::State;
use crate::decide;
use crate::provider::{Kind, Progress, Tool};
use crate::threads::{Head, Item};
use petitcarnets as tea;

impl Screen {
    /// The threads that hold each word searched for: first those that need
    /// the person, then those at work.
    pub(super) fn found(&self) -> Vec<&Head> {
        let search = self.search.to_lowercase();
        let words: Vec<&str> = search.split_whitespace().collect();
        let holds = |h: &&Head| {
            let text = || format!("{} {} {} {}", h.title, h.folder, h.branch, h.agent);
            words.is_empty() || {
                let text = text().to_lowercase();
                words.iter().all(|w| text.contains(w))
            }
        };
        let mut found: Vec<&Head> = self.heads.iter().filter(holds).collect();
        found.sort_by_key(|head| self.turn_of(head));
        found
    }

    pub(super) fn live_of(&self, head: &Head) -> Option<&Live> {
        self.live.iter().find(|l| l.talk.head.id == head.id)
    }

    fn turn_of(&self, head: &Head) -> u8 {
        let live = self.live_of(head);
        let (state, unseen) = live.map_or((State::Idle, false), |l| (l.talk.state, l.unseen));
        decide::turn_in_list(state as u8, unseen)
    }

    /// What stands above the threads that are kept in one place.
    pub(super) fn place(&self, head: &Head) -> &'static str {
        match (self.turn_of(head), head.pinned, head.settled) {
            (0..=2, ..) => "Needs you",
            (3, ..) => "Working",
            (_, true, _) => "Pinned",
            (_, _, true) => "Archived",
            _ => "Threads",
        }
    }

    /// How many threads wait for the person.
    pub(super) fn count_who_need_the_person(&self) -> usize {
        let turn = |l: &&Live| decide::turn_in_list(l.talk.state as u8, l.unseen);
        self.live.iter().filter(|l| turn(l) <= 2).count()
    }

    /// The title of the window: a taskbar or a phone shows it, so it begins
    /// with how many threads wait for the person.
    pub(super) fn window_title(&self) -> String {
        let title = match self.talk().head.title.as_str() {
            "" => "dot ai".to_owned(),
            title => format!("{} · dot ai", shown_in_line(title)),
        };
        match self.count_who_need_the_person() {
            0 => title,
            count => format!("({count}) {title}"),
        }
    }

    /// What a thread needs, or does, in one line; `None` of one at rest.
    pub(super) fn reason(&self, head: &Head) -> Option<String> {
        let live = self.live_of(head)?;
        let items = live.talk.items.iter().rev();
        match live.talk.state {
            State::Asking => {
                let question = live.talk.questions.front()?;
                Some(said_of(question.kind, &question.title))
            }
            State::Working => {
                let runs = |t: &&Tool| t.progress == Progress::Running;
                let mut tools = items.filter_map(|i| match i {
                    Item::Tool(tool) => Some(tool),
                    _ => None,
                });
                let tool = tools.find(runs).map(|t| said_of(t.kind, &t.title));
                Some(tool.unwrap_or_else(|| "Thinking".to_owned()))
            }
            State::Failed if live.unseen => items.into_iter().find_map(|i| match i {
                Item::Note(why) => Some(why.clone()),
                _ => None,
            }),
            State::Idle if live.unseen => {
                let is_limit =
                    |i: &&Item| matches!(i, Item::Note(why) if why.starts_with("The limit of "));
                let latest = items.clone().take_while(|i| !matches!(i, Item::User(_)));
                if let Some(Item::Note(why)) = latest.into_iter().find(is_limit) {
                    return Some(why.clone());
                }
                let mut turn = items.take_while(|i| !matches!(i, Item::User(_)));
                let changed = turn.find_map(|i| match i {
                    Item::Changes(_, _, files) => Some(files.len()),
                    _ => None,
                });
                Some(match changed {
                    None => "Answered".to_owned(),
                    Some(1) => "Changed 1 file".to_owned(),
                    Some(count) => format!("Changed {count} files"),
                })
            }
            _ => None,
        }
    }

    /// The thread chosen in the list, by its name: news may move it.
    pub(super) fn chosen_in_list(&self) -> Option<String> {
        let is_there = self.focus == Focus::Threads;
        let found = is_there.then(|| self.found());
        found?.get(self.row).map(|h| h.id.clone())
    }

    /// Chooses that thread again, wherever it stands now.
    pub(super) fn choose_in_list(&mut self, id: Option<&str>) {
        let Some(id) = id else { return };
        let place = self.found().iter().position(|h| h.id == id);
        self.row = place.unwrap_or(self.row);
    }

    /// Back in the list after a look: at the next thread that needs the
    /// person, else at the one looked at.
    pub(super) fn back_to_the_list(&mut self) {
        let id = self.talk().head.id.clone();
        self.looking = false;
        self.focus_threads();
        if self.found().first().is_none_or(|h| self.turn_of(h) > 2) {
            self.choose_in_list(Some(&id));
        }
    }

    pub(super) fn threads_key(&mut self, name: &str, key: &tea::Key) {
        let count = self.found().len();
        match name {
            "up" => self.row = self.row.saturating_sub(1),
            "down" => self.row = (self.row + 1).min(count.saturating_sub(1)),
            "enter" => _ = self.open_chosen(),
            "space" if self.search.is_empty() => self.looking = self.open_chosen(),
            "ctrl+x" => self.stop_chosen(),
            "ctrl+t" => {
                if self.show_chosen() {
                    let _ = self.run(Command::Pin);
                    let id = self.talk().head.id.clone();
                    self.choose_in_list(Some(&id));
                }
            }
            "ctrl+r" => {
                if self.show_chosen() {
                    self.menu = Some(Menu::new("Name", Source::Own, Vec::new()));
                }
            }
            "tab" | "right" => self.focus_composer(),
            "backspace" => {
                self.search.pop();
                self.row = 0;
            }
            _ if !key.text.is_empty() => {
                self.search.push_str(&key.text);
                self.row = 0;
            }
            _ => {}
        }
    }

    /// Shows the thread chosen, with the keys still in the list. Whether
    /// there is one.
    fn show_chosen(&mut self) -> bool {
        let head = self.found().get(self.row).map(|h| (*h).clone());
        let Some(head) = head else { return false };
        if head.id != self.talk().head.id {
            self.show(&head);
        }
        // What was new of it is seen now, so it may stand elsewhere.
        self.choose_in_list(Some(&head.id));
        true
    }

    fn open_chosen(&mut self) -> bool {
        let is_there = self.show_chosen();
        if is_there {
            self.focus_composer();
        }
        is_there
    }

    /// Stops the agent chosen; one at rest is deleted at the second time.
    fn stop_chosen(&mut self) {
        let before = self.talk().head.id.clone();
        if !self.show_chosen() {
            return;
        }
        let is_same = before == self.talk().head.id;
        if self.talk().is_busy() {
            self.stop();
        } else if self.again == DELETE && is_same {
            self.again = "";
            let _ = self.run(Command::Delete);
            self.row = self.row.min(self.found().len().saturating_sub(1));
        } else {
            self.again = DELETE;
            "Ctrl+X again deletes this thread.".clone_into(&mut self.notice);
        }
    }
}

/// What a thread's line says at its end, and whether it asks for the person.
pub(super) fn status(state: State, unseen: bool) -> Option<&'static str> {
    match decide::urgency(state as u8, unseen) {
        decide::AN_ANSWER => Some("Approval"),
        decide::A_FAILURE => Some("Failed"),
        decide::A_RESULT => Some("Done"),
        decide::PATIENCE => Some("Working"),
        _ => None,
    }
}

/// A call or a question in a few words.
fn said_of(kind: Kind, title: &str) -> String {
    let verb = match kind {
        Kind::Run => "Run ",
        Kind::Edit => "Change ",
        Kind::Read => "Read ",
        Kind::Fetch => "Fetch ",
        Kind::Other => "",
    };
    format!("{verb}{title}")
}
