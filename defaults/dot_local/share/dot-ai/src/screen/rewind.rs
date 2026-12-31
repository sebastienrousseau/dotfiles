// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `/rewind`: back to an earlier point, in the conversation, the files, or
//! both. Nothing is lost: the thread as it was is archived, and the files can
//! be brought back the same way.

use super::menu::{Choice, Entry, Menu, Source};
use super::{Live, News, Screen};
use crate::conversation::Conversation;
use crate::threads::{Head, Item};
use crate::undo::{self, Undone};
use std::collections::BTreeSet;
use std::fmt::Write as _;
use std::path::PathBuf;

/// What goes back.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum What {
    /// The files and the conversation.
    Both,
    /// The conversation.
    Talk,
    /// The files.
    Files,
}

/// The trees before and after each turn from the item `from` on.
fn turns(items: &[Item], from: usize) -> Vec<(String, String)> {
    let trees = |item: &Item| match item {
        Item::Changes(before, after, _) => Some((before.clone(), after.clone())),
        _ => None,
    };
    items[from..].iter().filter_map(trees).collect()
}

/// How many files the turns from the item `from` on have changed.
fn count_files(items: &[Item], from: usize) -> String {
    let mut paths = BTreeSet::new();
    for item in &items[from..] {
        if let Item::Changes(_, _, files) = item {
            paths.extend(files.iter().map(|f| f.path.as_str()));
        }
    }
    files_of(paths.len())
}

/// What the person said there.
fn said(item: &Item) -> String {
    if let Item::User(text) = item {
        text.clone()
    } else {
        String::new()
    }
}

fn files_of(count: usize) -> String {
    match count {
        0 => String::new(),
        1 => "1 file".to_owned(),
        _ => format!("{count} files"),
    }
}

impl Screen {
    /// The messages to go back to, the latest first, and what became of the
    /// files since. Above them stands the last change of files alone: what a
    /// turn did, or what going back did.
    pub(super) fn rewind_menu(&self) -> Menu {
        let items = &self.talk().items;
        let mut entries = Vec::new();
        let is_change = |i: &Item| matches!(i, Item::Changes(..));
        if let Some(at) = items.iter().rposition(is_change) {
            let choice = Choice::GoBack(at, What::Files);
            let count = count_files(items, at);
            entries.push(Entry::new("Only the last change of files", count, choice));
        }
        for (at, item) in items.iter().enumerate().rev() {
            if let Item::User(text) = item {
                let line = text.lines().next().unwrap_or_default();
                let count = count_files(items, at);
                entries.push(Entry::new(line, count, Choice::Rewind(at)));
            }
        }
        Menu::new("Go back to before", Source::Own, entries)
    }

    /// Asks what goes back to before the item `at`; where no file changed
    /// since, only the conversation can.
    pub(super) fn rewind_to(&mut self, at: usize) {
        let count = count_files(&self.talk().items, at);
        if count.is_empty() {
            self.go_back_to(at, What::Talk);
            return;
        }
        let entry = |label, detail: &str, what| Entry::new(label, detail, Choice::GoBack(at, what));
        let entries = vec![
            entry("The files and the conversation", &count, What::Both),
            entry("The conversation", "files stay", What::Talk),
            entry("The files", &count, What::Files),
        ];
        self.menu = Some(Menu::new("What goes back?", Source::Own, entries));
    }

    /// Goes back to before the item `at`.
    pub(super) fn go_back_to(&mut self, at: usize, what: What) {
        let folder = self.talk().head.folder.clone();
        let mut here = self.live.iter().filter(|l| l.talk.head.folder == folder);
        if here.any(|l| l.talk.is_busy() || l.counting) {
            "An agent works in this folder: stop it first, or wait.".clone_into(&mut self.notice);
            return;
        }
        if what == What::Talk {
            self.fork_before(at, None);
            return;
        }
        let live = &mut self.live[self.at];
        // A message has to wait until the files are back.
        live.counting = true;
        let (id, turns) = (live.talk.head.id.clone(), turns(&live.talk.items, at));
        let folder = PathBuf::from(folder);
        "Putting the files back…".clone_into(&mut self.notice);
        self.apart(move || News::Undone(id, at, what, undo::undo(&folder, &turns)));
    }

    /// The files are back, or not.
    pub(super) fn went_back(
        &mut self,
        thread: usize,
        at: usize,
        what: What,
        done: Result<Undone, String>,
    ) {
        self.live[thread].counting = false;
        let done = match done {
            Ok(done) => done,
            Err(why) => {
                self.notice = format!("The files stay as they are: {why}.");
                self.next_in_queue(thread);
                return;
            }
        };
        let told = told(&done);
        self.notice.clone_from(&told);
        let (before, after) = done.trees;
        let items = [Item::Note(told), Item::Changes(before, after, done.files)];
        if what == What::Both && thread == self.at {
            self.fork_before(at, Some(items));
            return;
        }
        self.live[thread].talk.items.extend(items);
        self.keep(thread);
        self.redraw();
        self.next_in_queue(thread);
    }

    /// Goes on from before the item `at` in a thread of its own, with that
    /// message in the box; the thread as it was is archived.
    fn fork_before(&mut self, at: usize, more: Option<[Item; 2]>) {
        let steps = self.live[self.at].talk.close();
        self.take(self.at, steps);
        let head = Head {
            id: String::new(),
            session: String::new(),
            settled: false,
            ..self.talk().head.clone()
        };
        let mut items = self.talk().items[..at].to_vec();
        items.extend(more.into_iter().flatten());
        let message = said(&self.talk().items[at]);
        self.live[self.at].talk.head.settled = true;
        self.live[self.at].talk.head.pinned = false;
        self.keep(self.at);
        let mut talk = Conversation::new(head, items);
        talk.kept = 0;
        self.open_new(Live::new(talk));
        self.focus_composer();
        self.composer.set_value(&message);
        self.composer.move_to_end();
    }
}

/// What came of putting the files back, in a line.
pub(super) fn told(done: &Undone) -> String {
    let mut told = match done.files.len() {
        0 => "No file was put back.".to_owned(),
        1 => "1 file is as it was.".to_owned(),
        count => format!("{count} files are as they were."),
    };
    if !done.kept.is_empty() {
        let names = done.kept.iter().take(3).map(String::as_str);
        let names = names.collect::<Vec<_>>().join(", ");
        let more = if done.kept.len() > 3 { ", …" } else { "" };
        let _ = write!(told, " Changed since, so left alone: {names}{more}.");
    }
    if let Some(why) = &done.failed {
        let _ = write!(told, " The rest was not: {why}.");
    }
    told
}
