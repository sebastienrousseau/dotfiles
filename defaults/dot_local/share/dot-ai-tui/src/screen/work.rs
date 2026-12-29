// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The threads at work: messages out, news in, and all of it kept on disk.

use super::{Live, Message, News, Screen};
use crate::changes;
use crate::conversation::{Conversation, State, Step};
use crate::decide;
use crate::process::{Process, Signal};
use crate::threads::{Head, Item, sort};
use petitcarnets as tea;
use std::path::PathBuf;

/// The files offered after `@`, at most.
const FILES: usize = 20_000;

impl Screen {
    /// Sends the person's message in the thread shown.
    pub(super) fn send(&mut self, text: &str) {
        let now = (self.world.now)();
        let live = &mut self.live[self.at];
        if live.counting {
            live.talk.queue.push_back(text.to_owned());
            return;
        }
        let steers = live.talk.is_busy();
        let steps = live.talk.send(text);
        live.talk.head.updated = now;
        if live.talk.head.id.is_empty() {
            live.talk.head.id = format!("{now:x}-{:x}-{:x}", std::process::id(), self.runs);
        }
        self.up = 0;
        if steers {
            self.take(self.at, steps);
        } else {
            self.begin(steps, now);
        }
        self.keep(self.at);
    }

    /// Begins a turn: first the project as it is, then the agent.
    fn begin(&mut self, steps: Vec<Step>, now: u64) {
        self.runs += 1;
        let run = self.runs;
        let live = &mut self.live[self.at];
        if live.process.is_none() {
            live.run = run;
        }
        let run = live.run;
        live.began = now;
        live.held = Some(steps);
        let folder = PathBuf::from(&live.talk.head.folder);
        self.apart(move || News::Before(run, changes::snapshot(&folder)));
    }

    /// Does the steps, or holds them while the snapshot is made.
    pub(super) fn take(&mut self, at: usize, steps: Vec<Step>) {
        if let Some(held) = &mut self.live[at].held {
            held.extend(steps);
            return;
        }
        for step in steps {
            let live = &mut self.live[at];
            match step {
                Step::Write(words) => {
                    if let Some(process) = &live.process {
                        process.write(&words);
                    }
                }
                Step::End => {
                    live.process = None;
                    self.runs += 1;
                    self.live[at].run = self.runs;
                }
                Step::Start(words) => self.start(at, &words),
            }
        }
    }

    fn start(&mut self, at: usize, words: &[String]) {
        let live = &mut self.live[at];
        let (run, news) = (live.run, self.news.clone());
        let tell = move |signal| {
            news.send(News::Agent(run, signal));
        };
        let once = words.get(1).is_some_and(|w| w == "run");
        match Process::start(&self.world.program, words, &live.talk.head.folder, tell) {
            Ok(mut process) => {
                if once {
                    process.finish_input();
                }
                live.process = Some(process);
            }
            Err(error) => {
                let why = format!("{} did not start: {error}", self.world.program);
                live.talk.ended(Some(why));
                self.finished(at);
            }
        }
    }

    pub(super) fn hear(&mut self, news: Vec<News>) -> tea::Cmd<Message> {
        let mut cmds = Vec::new();
        for news in news {
            cmds.push(self.hear_one(news));
        }
        tea::batch(cmds)
    }

    /// The thread that a piece of news is about; `None` when it is of all, or
    /// of one that is gone.
    fn thread_of(&self, news: &News) -> Option<usize> {
        self.live.iter().position(|l| match news {
            News::Agent(run, _) | News::Before(run, _) => l.run == *run,
            News::Changed(id, ..) | News::Branch(id, _) => l.talk.head.id == *id,
            _ => false,
        })
    }

    fn hear_one(&mut self, news: News) -> tea::Cmd<Message> {
        match (self.thread_of(&news), news) {
            (Some(at), News::Agent(_, signal)) => return self.agent_said(at, signal),
            (Some(at), News::Before(_, tree)) => {
                self.live[at].before = tree;
                let held = self.live[at].held.take().unwrap_or_default();
                self.take(at, held);
            }
            (Some(at), News::Changed(_, before, after, files)) => {
                self.changed(at, before, after, files);
            }
            (Some(at), News::Branch(_, branch)) => self.live[at].talk.head.branch = branch,
            (_, News::Files(files)) => {
                self.files = files;
                self.fill_files();
            }
            (_, News::Page(title, text)) => self.show_page(&title, &text),
            (_, News::Worktree(made)) => self.worktree_made(made),
            // Of a thread that is gone.
            _ => {}
        }
        tea::Cmd::none()
    }

    fn agent_said(&mut self, at: usize, signal: Signal) -> tea::Cmd<Message> {
        let before = self.live[at].talk.state;
        match signal {
            Signal::Line(line) => {
                let steps = self.live[at].talk.read(&line);
                self.take(at, steps);
            }
            Signal::Ended(why) => {
                self.live[at].process = None;
                self.live[at].talk.ended(why);
            }
        }
        let after = self.live[at].talk.state;
        let was_busy = matches!(before, State::Working | State::Asking);
        let is_busy = self.live[at].talk.is_busy();
        if was_busy && !is_busy {
            self.finished(at);
        } else {
            self.keep(at);
        }
        let calls = after != before && (after == State::Asking || (was_busy && !is_busy));
        // The bell, for a person who looks elsewhere.
        if calls && (!self.focused || at != self.at) {
            tea::raw("\x07")
        } else {
            tea::Cmd::none()
        }
    }

    /// The turn is over: how long it took, and what it changed.
    pub(super) fn finished(&mut self, at: usize) {
        let now = (self.world.now)();
        let shown = at == self.at && self.focused;
        let live = &mut self.live[at];
        live.held = None;
        live.talk
            .items
            .push(Item::Worked(now.saturating_sub(live.began)));
        live.talk.head.updated = now;
        live.unseen = !shown;
        let (state, waiting) = (live.talk.state as u8, live.talk.queue.len());
        if !decide::sends_the_next(state, self.stopped(at), waiting) {
            self.return_queue(at);
        }
        let live = &mut self.live[at];
        let Some(before) = live.before.take() else {
            self.keep(at);
            return self.next_in_queue(at);
        };
        live.counting = true;
        let (id, folder) = (
            live.talk.head.id.clone(),
            PathBuf::from(&live.talk.head.folder),
        );
        self.apart(move || {
            let after = changes::snapshot(&folder).unwrap_or_else(|| before.clone());
            let files = changes::between(&folder, &before, &after);
            News::Changed(id, before, after, files)
        });
        self.keep(at);
    }

    /// Stops the turn of the thread shown.
    pub(super) fn stop(&mut self) {
        let at = self.at;
        let live = &mut self.live[at];
        if !live.talk.is_busy() {
            return;
        }
        // Not begun yet: then it does not begin.
        let early = live.held.take().is_some();
        let steps = if early {
            live.talk.close()
        } else {
            live.talk.stop()
        };
        self.take(at, steps);
        if !self.live[at].talk.is_busy() {
            self.finished(at);
        }
    }

    fn stopped(&self, at: usize) -> bool {
        let items = &self.live[at].talk.items;
        items
            .iter()
            .rev()
            .nth(1)
            .is_some_and(|i| *i == Item::Note("Stopped".to_owned()))
    }

    /// After a stop or a failure, what waited goes back to the composer:
    /// nothing runs that the person has not sent again.
    fn return_queue(&mut self, at: usize) {
        let waiting: Vec<String> = self.live[at].talk.queue.drain(..).collect();
        if waiting.is_empty() {
            return;
        }
        let waiting = waiting.join("\n");
        if at == self.at {
            self.composer.insert_string(&waiting);
        } else {
            self.live[at].draft.push_str(&waiting);
        }
    }

    fn changed(&mut self, at: usize, before: String, after: String, files: Vec<changes::File>) {
        let live = &mut self.live[at];
        live.counting = false;
        if !files.is_empty() {
            live.talk.items.push(Item::Changes(before, after, files));
        }
        let (id, folder) = (
            live.talk.head.id.clone(),
            PathBuf::from(&live.talk.head.folder),
        );
        self.apart(move || News::Branch(id, changes::branch(&folder)));
        self.keep(at);
        self.next_in_queue(at);
    }

    fn next_in_queue(&mut self, at: usize) {
        let Some(text) = self.live[at].talk.queue.pop_front() else {
            return;
        };
        let shown = std::mem::replace(&mut self.at, at);
        self.send(&text);
        self.at = shown;
    }

    /// Keeps what is new of a thread, on disk and in the list. What could not
    /// be written is new still, the next time.
    pub(super) fn keep(&mut self, at: usize) {
        let live = &mut self.live[at];
        let ours = live.talk.head.clone();
        if ours.id.is_empty() {
            return;
        }
        let new = live.talk.settled_items();
        let (count, added) = (new.len(), self.world.store.append(&ours.id, new));
        live.talk.kept = decide::kept_after(live.talk.kept, count, added.is_ok());
        let mut failed = added.err();
        if ours != live.saved {
            let head = match self.world.store.update(&live.saved, &ours) {
                Ok(head) => {
                    live.is_saved_as(&head);
                    head
                }
                Err(error) => {
                    failed = Some(error);
                    ours
                }
            };
            self.enlist(head);
        }
        if let Some(error) = failed {
            self.notice = format!("This thread cannot be saved: {error}");
        }
    }

    /// Puts the line of a thread into the list.
    fn enlist(&mut self, head: Head) {
        self.heads.retain(|h| h.id != head.id);
        self.heads.push(head);
        sort(&mut self.heads);
    }

    /// Shows the thread of `head`, reading it when it is not open yet.
    pub(super) fn show(&mut self, head: &Head) {
        self.leave();
        let open = self.live.iter().position(|l| l.talk.head.id == head.id);
        self.at = open.unwrap_or_else(|| {
            let store = &self.world.store;
            // Another screen may have gone on with it since the list was read.
            let now = store.head(&head.id).unwrap_or_else(|| head.clone());
            let talk = Conversation::new(now, store.items(&head.id));
            self.live.push(Live::new(talk));
            self.live.len() - 1
        });
        self.arrive();
    }

    /// Shows a new thread, in `folder` when one is given.
    pub(super) fn show_new(&mut self, folder: Option<PathBuf>) {
        let mut head = self.new_head();
        if let Some(folder) = folder {
            head.branch = changes::branch(&folder);
            head.folder = folder.to_string_lossy().into_owned();
        }
        self.leave();
        self.live
            .push(Live::new(Conversation::new(head, Vec::new())));
        self.at = self.live.len() - 1;
        self.arrive();
    }

    /// Puts what is written aside; a new thread with nothing in it goes.
    fn leave(&mut self) {
        let written = self.composer.value();
        self.live[self.at].draft = written;
        let live = &self.live[self.at];
        if live.talk.head.id.is_empty() && live.draft.trim().is_empty() {
            self.live.remove(self.at);
        }
    }

    fn arrive(&mut self) {
        let live = &mut self.live[self.at];
        live.unseen = false;
        self.composer.set_value(&std::mem::take(&mut live.draft));
        self.open.clear();
        self.files.clear();
        self.up = 0;
        self.page = None;
        self.redraw();
    }

    /// Asks for the files of the project, for `@`.
    pub(super) fn ask_files(&self) {
        let folder = PathBuf::from(&self.talk().head.folder);
        self.apart(move || News::Files(changes::files(&folder, FILES)));
    }
}
