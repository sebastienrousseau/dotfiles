// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Tells the rest of `dot` how each agent here is, so that `dot ai status`,
//! the bar and the notification know of one that waits for the person.

use super::{Live, Screen};
use crate::decide;
use crate::watch::Event;

/// The state, and the event of a hook that has the same meaning, by the
/// answer of [`decide::told`].
const WORDS: [(&str, &str); 5] = [
    ("idle", "Stop"),
    ("running", "UserPromptSubmit"),
    ("blocked", "PermissionRequest"),
    ("error", "StopFailure"),
    ("gone", "SessionEnd"),
];

impl Screen {
    /// Says what has changed since it was last said.
    pub(super) fn tell(&mut self) {
        for at in 0..self.live.len() {
            let live = &self.live[at];
            let state = decide::told(live.talk.state as u8, live.process.is_some());
            self.tell_of(at, state);
        }
    }

    /// Says that one is gone: the screen ends, and its agents with it.
    pub(super) fn tell_gone(&mut self, at: usize) {
        self.tell_of(at, decide::GONE);
    }

    fn tell_of(&mut self, at: usize, state: u8) {
        let now = (self.world.now)();
        let live = &mut self.live[at];
        let new = event(live, state, now);
        let old = live.told.take();
        let same = old.as_ref().filter(|old| old.key() == new.key());
        let is_gone = state == decide::GONE;
        if same.map_or(is_gone, |old| old.state == new.state) {
            live.told = old;
            return;
        }
        // The thread goes on with another agent, or in another session.
        if let (None, Some(old)) = (same, old.clone()) {
            self.world.board.tell(&Event {
                second: new.second,
                ..gone(old)
            });
        }
        if new.session.is_empty() {
            return;
        }
        self.world.board.tell(&new);
        self.live[at].told = (!is_gone).then_some(new);
    }
}

fn gone(event: Event) -> Event {
    let (state, name) = WORDS[usize::from(decide::GONE)];
    Event {
        state: state.to_owned(),
        event: name.to_owned(),
        ..event
    }
}

fn event(live: &Live, state: u8, now: u64) -> Event {
    let (state, event) = WORDS[usize::from(state)];
    let head = &live.talk.head;
    Event {
        agent: head.agent.clone(),
        session: head.session.clone(),
        state: state.to_owned(),
        event: event.to_owned(),
        folder: head.folder.clone(),
        second: i64::try_from(now).unwrap_or_default(),
    }
}
