// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The list of threads: project and age, title, branch and agent.

use super::frame::{Click, Part};
use super::rich::{ends, fill, shown_in_line};
use super::{Command, Focus, Screen, status};
use crate::conversation::State;
use crate::threads::Head;
use petitcarnets::style::Style;

impl Screen {
    /// The threads that hold each word searched for.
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
        self.heads.iter().filter(holds).collect()
    }

    /// The list, `columns` wide and `rows` high.
    pub(super) fn sidebar_part(&self, columns: usize, rows: usize) -> Part {
        let theme = &self.theme;
        let mut part = Part::new(columns);
        let searching = self.focus == Focus::Threads;
        let new = theme.accent.paint("+ New");
        part.click(
            &ends(
                &theme.strong.paint(" dot ai"),
                &new,
                columns - 1,
                Style::new(),
            ),
            Click::Command(Command::Clear),
        );
        let search = match (searching, self.search.as_str()) {
            (true, text) => format!(" {} {}▏", theme.accent.paint("/"), shown_in_line(text)),
            (false, _) => theme.muted.paint(" / Search"),
        };
        part.click(&search, Click::Command(Command::Threads));
        part.line("");
        let found = self.found();
        if found.is_empty() {
            let none = if self.search.is_empty() {
                " No threads yet"
            } else {
                " No thread found"
            };
            part.line(&theme.muted.paint(none));
        }
        // The chosen thread is always in sight.
        let room = rows.saturating_sub(part.lines.len());
        let is_there = searching && self.row < found.len();
        let chosen = if is_there { self.row } else { 0 };
        let (list, end) = self.list(&found, chosen, room, rows < 24, columns);
        part.add_from(list, end.saturating_sub(room));
        part
    }

    /// The threads of `found` that can be in sight in `room` rows with the
    /// one at `chosen`, and the row after that: a line for each in a `low`
    /// window. Of thousands, the others are not drawn.
    pub(super) fn list(
        &self,
        found: &[&Head],
        chosen: usize,
        room: usize,
        low: bool,
        columns: usize,
    ) -> (Part, usize) {
        let (mut part, mut end) = (Part::new(columns), 0);
        let from = chosen.saturating_sub(room);
        let mut section = from.checked_sub(1).map_or("", |i| place(found[i]));
        for (i, head) in found
            .iter()
            .enumerate()
            .skip(from)
            .take(chosen - from + room)
        {
            let name = place(head);
            if name != section && !name.is_empty() {
                part.line(&self.theme.muted.paint(&format!(" {name}")));
            }
            section = name;
            let is_chosen = self.focus == Focus::Threads && i == self.row;
            self.entry(head, is_chosen, low, &mut part);
            if i == chosen {
                end = part.lines.len();
            }
            if !low {
                part.line("");
            }
        }
        (part, end)
    }

    /// What the line of a thread says at its end: how it goes there, or its
    /// age.
    fn news_of(&self, head: &Head, ground: Style) -> String {
        let theme = &self.theme;
        let live = self.live.iter().find(|l| l.talk.head.id == head.id);
        let (state, unseen) = live.map_or((State::Idle, false), |l| (l.talk.state, l.unseen));
        let Some(word) = status(state, unseen) else {
            let ago = (self.world.now)().saturating_sub(head.updated);
            return theme.muted.inherit(ground).paint(&age(ago));
        };
        let style = match state {
            State::Asking => theme.warning,
            State::Working => theme.accent,
            State::Failed => theme.bad,
            State::Idle => theme.good,
        };
        style.inherit(ground).paint(word)
    }

    fn entry(&self, head: &Head, chosen: bool, low: bool, part: &mut Part) {
        let theme = &self.theme;
        let shown_now = head.id == self.talk().head.id;
        let ground = if chosen || (shown_now && self.focus != Focus::Threads) {
            theme.raised
        } else {
            Style::new()
        };
        let ink = |style: Style| style.inherit(ground);
        let columns = part.columns.saturating_sub(2);
        let right = self.news_of(head, ground);
        let title = if head.title.is_empty() {
            "New thread"
        } else {
            &head.title
        };
        let plain = shown_in_line;
        let entry_row = |left: String, end: String| {
            let text = format!(
                "{}{}",
                ground.paint(" "),
                ends(&left, &end, columns, ground)
            );
            fill(&text, part.columns.saturating_sub(1), ground)
        };
        let title_style = if shown_now { theme.strong } else { theme.text };
        let badge = theme.badge(head.project(), ground);
        let space = ground.paint(" ");
        let title = ink(title_style).paint(&plain(title));
        let rows = if low {
            vec![entry_row(format!("{badge}{space}{title}"), right)]
        } else {
            let project = ink(theme.muted).paint(&plain(head.project()));
            let branch = ink(theme.muted).paint(&plain(&head.branch));
            vec![
                entry_row(format!("{badge}{space}{project}"), right),
                entry_row(title, String::new()),
                entry_row(branch, ink(theme.muted).paint(&head.agent)),
            ]
        };
        for row in rows {
            part.click(&row, Click::Thread(head.id.clone()));
        }
    }
}

/// What stands above the threads that are kept in one place.
const fn place(head: &Head) -> &'static str {
    match (head.pinned, head.settled) {
        (true, _) => "Pinned",
        (_, true) => "Settled",
        _ => "",
    }
}

/// How long ago, in one short word.
pub(super) fn age(seconds: u64) -> String {
    match seconds {
        0..60 => "now".to_owned(),
        60..3600 => format!("{}m", seconds / 60),
        3600..86_400 => format!("{}h", seconds / 3600),
        _ => format!("{}d", seconds / 86_400),
    }
}
