// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The threads at work: messages out, news in, and all of it kept on disk.

use super::{Live, Message, News, Screen};
use crate::beonux;
use crate::changes;
use crate::conversation::{Conversation, Step};
use crate::decide;
use crate::process::{Process, Signal};
use crate::provider::asks;
use crate::threads::{Head, Item, sort};
use petitcarnets as tea;
use std::path::PathBuf;

/// The files offered after `@`, at most.
const FILES: usize = 20_000;

/// How many agents with nothing to do stay loaded besides the one shown: an
/// AI CLI takes some hundred megabytes, and starts again in a moment.
const AT_REST: usize = 4;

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
        if !steers && !self.may_begin() {
            self.composer.set_value(text);
            return;
        }
        let live = &mut self.live[self.at];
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
    pub(super) fn begin(&mut self, steps: Vec<Step>, now: u64) {
        self.runs += 1;
        let run = self.runs;
        let live = &mut self.live[self.at];
        if live.process.is_none() {
            live.run = run;
        }
        let run = live.run;
        live.began = now;
        live.clock(now);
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
        let ours = words.first().is_some_and(|w| w == beonux::NAME);
        let program = if ours {
            &self.world.itself
        } else {
            &self.world.program
        };
        let head = &live.talk.head;
        let variables = asks::variables(&head.agent, head.access);
        // An agent that cannot be made to ask does not start.
        let started = asks::prepare(&head.agent, head.access, &self.world.home)
            .and_then(|()| Process::start(program, words, &head.folder, variables, tell));
        match started {
            Ok(mut process) => {
                if once {
                    process.finish_input();
                }
                live.process = Some(process);
            }
            Err(error) => {
                let why = format!("{program} did not start: {error}");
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
            News::Changed(id, ..) | News::Branch(id, _) | News::Undone(id, ..) => {
                l.talk.head.id == *id
            }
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
            (_, News::Page(title, text)) => {
                self.notice.clear();
                self.show_page(&title, &text);
            }
            (Some(at), News::Undone(_, item, what, done)) => self.went_back(at, item, what, done),
            (_, News::Worktree(made)) => self.worktree_made(made),
            (_, News::Asked(ask, folder)) => self.show_what_is_asked(ask, folder),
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
        self.live[at].clock((self.world.now)());
        let (before, after) = (before as u8, after as u8);
        if decide::is_over(before, after) {
            self.finished(at);
        } else {
            self.keep(at);
            self.keep_the_limit(at);
        }
        let is_seen = self.focused && at == self.at;
        if decide::rings(before, after, is_seen) {
            tea::raw("\x07")
        } else {
            tea::Cmd::none()
        }
    }

    /// The turn is over: how long it took, and what it changed.
    pub(super) fn finished(&mut self, at: usize) {
        let now = (self.world.now)();
        let shown = at == self.at && self.focused;
        self.unload_the_oldest();
        let live = &mut self.live[at];
        live.clock(now);
        (live.held, live.halted) = (None, None);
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
            let after = changes::snapshot(&folder).unwrap_or_default();
            let files = changes::between(&folder, &before, &after);
            News::Changed(id, before, after, files)
        });
        self.keep(at);
    }

    /// Ends the processes of all but the latest agents with nothing to do. A
    /// message goes on with their session; one without a session stays.
    fn unload_the_oldest(&mut self) {
        let rests = |(at, live): &(usize, &Live)| {
            let is_idle = !live.talk.is_busy() && !live.counting && *at != self.at;
            is_idle && live.process.is_some() && !live.talk.head.session.is_empty()
        };
        let all = self.live.iter().enumerate().filter(rests);
        let mut all: Vec<(u64, u64, usize)> = all
            .map(|(at, live)| (live.talk.head.updated, live.run, at))
            .collect();
        all.sort_unstable();
        let many = all.len().saturating_sub(AT_REST);
        for (_, _, at) in all.into_iter().take(many) {
            let steps = self.live[at].talk.close();
            self.take(at, steps);
        }
    }

    /// Stops the turn of the thread shown.
    pub(super) fn stop(&mut self) {
        self.stop_at(self.at);
    }

    pub(super) fn stop_at(&mut self, at: usize) {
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
            return self.finished(at);
        }
        let now = (self.world.now)();
        self.live[at].halted.get_or_insert(now);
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
        let queue = &mut self.live[at].talk.queue;
        let waiting = queue.make_contiguous().join("\n");
        queue.clear();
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

    pub(super) fn next_in_queue(&mut self, at: usize) {
        if self.over(at).is_some() {
            return self.return_queue(at);
        }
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
    pub(super) fn enlist(&mut self, head: Head) {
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
        if self.was_cut_off() {
            "This turn was cut off, or another window has it. A message goes on from here."
                .clone_into(&mut self.notice);
        }
    }

    /// Whether the last turn of the thread shown has no end, though no agent
    /// works: the computer or the program went away during it.
    fn was_cut_off(&self) -> bool {
        let talk = self.talk();
        let ends = |i: &Item| matches!(i, Item::Worked(_) | Item::Changes(..) | Item::Note(_));
        !talk.is_busy() && talk.items.last().is_some_and(|last| !ends(last))
    }

    /// Shows a new thread, in `folder` when one is given.
    pub(super) fn show_new(&mut self, folder: Option<PathBuf>) {
        let mut head = self.new_head();
        if let Some(folder) = folder {
            head.branch = changes::branch(&folder);
            head.folder = folder.to_string_lossy().into_owned();
        }
        self.open_new(Live::new(Conversation::new(head, Vec::new())));
    }

    /// Shows a thread that was not open yet.
    pub(super) fn open_new(&mut self, live: Live) {
        self.leave();
        self.live.push(live);
        self.at = self.live.len() - 1;
        self.arrive();
    }

    /// Puts what is written aside; a new thread with nothing in it goes, and so
    /// does what is only a copy of the disk.
    fn leave(&mut self) {
        let written = self.composer.value();
        self.live[self.at].draft = written;
        let live = &self.live[self.at];
        if live.talk.head.id.is_empty() && live.draft.trim().is_empty() {
            self.live.remove(self.at);
        }
        // No place in the list is in use here: both callers find theirs anew.
        self.live.retain(|live| !live.is_only_a_copy());
    }

    fn arrive(&mut self) {
        let live = &mut self.live[self.at];
        live.unseen = false;
        self.composer.set_value(&std::mem::take(&mut live.draft));
        self.open.clear();
        self.files.clear();
        self.up = 0;
        self.page = None;
        self.looking = false;
        self.redraw();
    }

    /// Asks for the files of the project, for `@`.
    pub(super) fn ask_files(&self) {
        let folder = PathBuf::from(&self.talk().head.folder);
        self.apart(move || News::Files(changes::files(&folder, FILES)));
    }
}
