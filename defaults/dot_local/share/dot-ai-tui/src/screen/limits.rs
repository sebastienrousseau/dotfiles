// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `/limit`: a thread's agent is stopped once it has used so much money, time
//! at work, or steps; whether or not anybody looks.

use super::menu::{Choice, Entry, Menu, Source};
use super::{Live, Screen};
use crate::conversation::State;
use crate::decide;
use crate::limit::{Amounts, dollars};
use crate::process::Process;
use crate::threads::Item;

/// How long an agent may take to stop, in seconds, before its process is
/// ended.
const PATIENCE: u64 = 2;

const HOW: &str = "Write a limit as $5, 30m or 50 steps, or some of them together; or off.";

/// After how many seconds without a word of an answer the person sees what the
/// tool says beside it.
const SILENT: u64 = 6;

/// Some limits to choose from.
const OFTEN: [(&str, &str); 4] = [
    ("$1", ""),
    ("$5", ""),
    ("30m", "at work"),
    ("$5 30m", "what comes first"),
];

impl Live {
    /// How many seconds it has worked that are not counted yet.
    fn working_for(&self, now: u64) -> u64 {
        let works = self.was == State::Working;
        if works {
            now.saturating_sub(self.since)
        } else {
            0
        }
    }

    /// What the tool has said beside an answer, when none has begun for a while:
    /// it may wait for the person, for a sign-in in the browser for one.
    pub(super) fn words_of_the_silent(&self, now: u64) -> Option<String> {
        let waits = self.talk.is_busy() && now.saturating_sub(self.began) >= SILENT;
        let has_answered = !matches!(self.talk.items.last(), Some(Item::User(_)));
        let words = self.process.as_ref().map(Process::said)?;
        (waits && !has_answered && !words.is_empty()).then_some(words)
    }

    /// Notes since when it does what it does, and counts the time it worked:
    /// the time it waits for an answer is the person's.
    pub(super) fn clock(&mut self, now: u64) {
        if self.was == self.talk.state {
            return;
        }
        self.talk.head.used.seconds += self.working_for(now);
        (self.was, self.since) = (self.talk.state, now);
    }
}

impl Screen {
    /// Why the agent of the thread `at` may not work now.
    pub(super) fn over(&self, at: usize) -> Option<String> {
        let live = &self.live[at];
        let more = live.working_for((self.world.now)());
        live.talk.over_its_limit(more)
    }

    /// Whether the thread shown may begin a turn; if not, it says why.
    pub(super) fn may_begin(&mut self) -> bool {
        let Some(why) = self.over(self.at) else {
            return true;
        };
        self.notice = format!("{why} /limit sets another.");
        false
    }

    /// Stops the agent of the thread `at` if it is over its limit. Ends its
    /// process if it does not stop, whoever asked it to: the next message
    /// takes its session up again.
    pub(super) fn keep_the_limit(&mut self, at: usize) {
        if !self.live[at].talk.is_busy() {
            self.live[at].halted = None;
            return;
        }
        let now = (self.world.now)();
        if let Some(since) = self.live[at].halted {
            if decide::is_reached(now.saturating_sub(since), PATIENCE) {
                let steps = self.live[at].talk.close();
                self.take(at, steps);
                self.finished(at);
            }
        } else if let Some(why) = self.over(at) {
            self.live[at].talk.items.push(Item::Note(why));
            self.stop_at(at);
        }
    }

    /// Sets the limit in `words`, or asks for one.
    pub(super) fn limit(&mut self, words: &str) {
        if words.is_empty() {
            self.menu = Some(self.limit_menu());
        } else if let Some(limit) = Amounts::of_words(words) {
            self.set_limit(limit);
        } else {
            HOW.clone_into(&mut self.notice);
        }
    }

    fn limit_menu(&self) -> Menu {
        let head = &self.talk().head;
        let entry = |(words, detail): (&str, &str)| {
            let limit = Amounts::of_words(words).unwrap_or_default();
            Entry::new(words, detail, Choice::Limit(limit))
        };
        let mut entries: Vec<Entry> = OFTEN.into_iter().map(entry).collect();
        let other = Choice::Write("/limit ".to_owned());
        entries.push(Entry::new("Another limit…", "$2 50 steps", other));
        if !head.limit.is_none() {
            entries.insert(0, entry(("off", "no limit")));
        }
        let title = if head.limit.is_none() {
            "Stop the agent after, from now".to_owned()
        } else {
            format!("Limit: {}", head.limit.of_used(head.used))
        };
        Menu::new(title, Source::Own, entries)
    }

    /// Limits the thread shown: what it used counts from now.
    pub(super) fn set_limit(&mut self, limit: Amounts) {
        let now = (self.world.now)();
        let live = &mut self.live[self.at];
        let refusal = if limit.money > 0 && !live.talk.knows_its_cost() {
            "What this agent costs is not known here. Limit its time: /limit 30m."
        } else if limit.steps > 0 && !live.talk.tells_its_steps() {
            "This agent does not tell its steps. Limit its time: /limit 30m."
        } else {
            ""
        };
        if !refusal.is_empty() {
            refusal.clone_into(&mut self.notice);
            return;
        }
        live.talk.head.limit = limit;
        live.talk.head.used = Amounts::default();
        if live.was == State::Working {
            live.since = now;
        }
        self.notice = if limit.is_none() {
            "No limit.".to_owned()
        } else {
            format!("Limit: {}.", limit.of_used(Amounts::default()))
        };
        self.keep(self.at);
    }

    /// What the thread has cost, or used of its limit, for the panel.
    pub(super) fn usage_line(&self) -> Option<(&'static str, String)> {
        let head = &self.talk().head;
        if !head.limit.is_none() {
            let mut used = head.used;
            let live = &self.live[self.at];
            used.seconds += live.working_for((self.world.now)());
            return Some(("Limit", head.limit.of_used(used)));
        }
        (head.used.money > 0).then(|| ("Cost", format!("about {}", dollars(head.used.money))))
    }
}
