// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What stands below the conversation: the menu, the agent's question, what
//! waits, and the box to write in.

use super::act::line_style;
use super::frame::{Click, Part};
use super::layout::Layout;
use super::menu::{Entry, Menu, SHOWN, Source};
use super::rich::{ends, flow, shown, shown_in_line, span, turns};
use super::theme::Theme;
use super::{Command, Focus, Screen};
use crate::provider::{Answer, Kind, Question, accesses};
use crate::sanitise::marked;
use petitcarnets::style::{Style, width};

impl Screen {
    /// Puts on `theme`: the box has styles of its own, which else bring colours
    /// and a ground along that are of no theme.
    pub(super) fn wear(&mut self, theme: &Theme) {
        self.theme = *theme;
        let mut styles = self.composer.styles();
        for state in [&mut styles.focused, &mut styles.blurred] {
            state.cursor_line = Style::new();
            state.placeholder = theme.muted;
        }
        self.composer.set_styles(styles);
    }

    /// The part, and the cursor's place in it. The box always fits; what is
    /// above it gets the rows that are left.
    pub(super) fn lower_part(&self, layout: Layout) -> (Part, Option<(usize, usize)>) {
        let mut part = Part::new(layout.text);
        let rows = self.rows_above_the_box(layout);
        // One thing at a time: a menu that is open has the keys.
        if let Some(menu) = &self.menu {
            self.menu_rows(menu, rows, &mut part);
        } else {
            if let Some(question) = self.talk().questions.front() {
                self.question_rows(question, rows, &mut part);
            }
            self.queue_rows(rows, &mut part);
        }
        let cursor = self.box_rows(&mut part);
        (part, cursor)
    }

    /// The rows for the menu or the question, and what waits.
    pub(super) fn rows_above_the_box(&self, layout: Layout) -> usize {
        let taken = layout.head + layout.foot + self.composer.height() + 3;
        usize::from(self.size.height).saturating_sub(taken)
    }

    /// The text of the question that is asked, in lines, and the room for them.
    pub(super) fn question_lines(&self, columns: usize, rows: usize) -> (Vec<String>, usize) {
        let Some(question) = self.talk().questions.front() else {
            return (Vec::new(), 0);
        };
        let text = shown(&marked(&question.text()));
        let line = |line: &str| {
            let is_change = question.kind == Kind::Edit;
            let own = is_change.then(|| line_style(line, &self.theme));
            span(line, own.unwrap_or(self.theme.text))
        };
        let spans: Vec<_> = text.split_inclusive('\n').map(line).collect();
        let lines = flow(&spans, columns.saturating_sub(2));
        let answers = answers(question.lasting, columns).len();
        let room = rows.saturating_sub(1 + answers);
        // In a high window the conversation it is about stays in sight.
        (lines, room.min((rows / 2).max(6)).max(1))
    }

    /// What waits for its turn, as far as there is room.
    pub(super) fn queue_rows(&self, rows: usize, part: &mut Part) {
        let queue = &self.talk().queue;
        let room = rows.saturating_sub(part.lines.len() + 1).min(3);
        for (i, text) in queue.iter().take(room).enumerate() {
            let more = queue.len() - i - 1;
            let text = if i + 1 == room && more > 0 {
                format!(" next: {} and {more} more", queue.len() - more)
            } else {
                format!(" next: {}", shown_in_line(text))
            };
            part.line(&self.theme.muted.paint(&text));
        }
    }

    fn box_rows(&self, part: &mut Part) -> Option<(usize, usize)> {
        let columns = part.columns;
        let active = self.focus == Focus::Composer;
        let edge = if active {
            self.theme.accent
        } else {
            self.theme.rule
        };
        let inner = columns.saturating_sub(4);
        let line = "─".repeat(columns.saturating_sub(2));
        let top = part.lines.len();
        part.click(&edge.paint(&format!("╭{line}╮")), Click::Composer);
        let side = edge.paint("│");
        let mut row = |text: &str, click| {
            let text = super::rich::fill(&super::rich::cut(text, inner), inner, Style::new());
            part.click(&format!("{side} {text} {side}"), click);
        };
        for text in self.composer.view().lines() {
            // What was put in the box is sent as it is; it is shown without
            // the marks that turn it. They take no column.
            row(&text.replace(turns, ""), Click::Composer);
        }
        let (left, right) = self.settings();
        row(
            &ends(&left, &right, inner, Style::new()),
            Click::Command(Command::Agent),
        );
        let settings = part.lines.len() - 1;
        part.click(&edge.paint(&format!("╰{line}╯")), Click::Composer);
        // Each setting is a place to click on.
        let mut at = 2;
        for (text, command) in self.setting_words() {
            let end = at + width(&text);
            part.clicks
                .push((settings, at, end, Click::Command(command)));
            at = end + 3;
        }
        let place = self
            .composer
            .cursor()
            .filter(|_| active && self.page.is_none())?;
        let (x, y) = (usize::from(place.x), usize::from(place.y));
        Some((2 + x.min(inner), top + 1 + y))
    }

    fn setting_words(&self) -> Vec<(String, Command)> {
        let head = &self.talk().head;
        let title = self.world.agents.iter().find(|a| a.name == head.agent);
        let agent = title.map_or(head.agent.as_str(), |a| &a.title);
        let model = self.talk().models.iter().find(|m| m.id == head.model);
        let model = model.map_or(head.model.as_str(), |m| &m.name);
        let model = if model.is_empty() {
            "Default model".to_owned()
        } else {
            shown_in_line(model)
        };
        let mut words = vec![
            (shown_in_line(agent), Command::Agent),
            (model, Command::Model),
        ];
        if !accesses(&head.agent).is_empty() {
            words.push((head.access.label().to_owned(), Command::Access));
        }
        words
    }

    /// The agent, model and access at the left, what Enter does at the right.
    pub(super) fn settings(&self) -> (String, String) {
        let theme = &self.theme;
        let words = self.setting_words();
        let words: Vec<String> = words.iter().map(|(w, _)| theme.muted.paint(w)).collect();
        let talk = self.talk();
        let right = match (talk.is_busy(), self.composer.value().trim().is_empty()) {
            (true, false) if self.answer_in_the_box().is_some() => {
                theme.accent.paint(match self.answer_in_the_box() {
                    Some(Answer::Decline) => "⏎ decline",
                    Some(Answer::Session) => "⏎ allow all",
                    _ => "⏎ allow",
                })
            }
            (true, true) => theme.bad.paint("■ stop"),
            (true, false) if !talk.steers() => theme.accent.paint("⏎ next"),
            (_, false) => theme.accent.paint("⏎ send"),
            (false, true) => String::new(),
        };
        (words.join(&theme.muted.paint(" · ")), right)
    }

    /// The question, with all of it to read, or how to.
    pub(super) fn question_rows(&self, question: &Question, rows: usize, part: &mut Part) {
        let theme = &self.theme;
        self.question_head(question, part);
        let (lines, room) = self.question_lines(part.columns, rows);
        let room = if lines.len() > room { room - 1 } else { room };
        for line in lines.iter().take(room) {
            part.click(&format!("  {line}"), Click::Question);
        }
        if lines.len() > room {
            let more = format!("  … v shows {} more", lines.len() - room);
            part.click(&theme.warning.paint(&more), Click::Question);
        }
        for row in answers(question.lasting, part.columns) {
            answer_row(row, theme, part);
        }
        if rows > 12 {
            part.line("");
        }
    }

    /// What is asked for, and how many questions there are.
    fn question_head(&self, question: &Question, part: &mut Part) {
        let what = match question.kind {
            Kind::Run => "run a command",
            Kind::Edit => "change files",
            Kind::Read => "read",
            Kind::Fetch => "reach the network",
            Kind::Other => "use a tool",
        };
        let count = match self.talk().questions.len() {
            0 | 1 => String::new(),
            waiting => format!("1 of {waiting}"),
        };
        let head = format!("Approval needed: {what}");
        let head = self.theme.warning.bold(true).paint(&head);
        let count = self.theme.muted.paint(&count);
        part.line(&ends(&head, &count, part.columns, Style::new()));
    }

    pub(super) fn menu_rows(&self, menu: &Menu, rows: usize, part: &mut Part) {
        self.menu_head(menu, part);
        let found = menu.found();
        if found.is_empty() {
            let none = match (menu.title.as_ref(), menu.typed.is_empty()) {
                ("Model" | "Name", false) => "  Enter uses this name",
                ("Name", true) => "  Write the new name of the thread",
                ("Files", _) if self.files.is_empty() => "  Reading the files…",
                _ => "  Nothing found",
            };
            part.line(&self.theme.muted.paint(none));
        }
        let room = rows.saturating_sub(1).clamp(1, SHOWN);
        for (i, entry) in found.iter().enumerate().skip(menu.first(room)).take(room) {
            let line = self.entry_row(entry, i == menu.row, part.columns);
            part.click(&line, Click::Entry(i));
        }
        if rows > 12 {
            part.line("");
        }
    }

    fn menu_head(&self, menu: &Menu, part: &mut Part) {
        let typed = if menu.source == Source::Own {
            format!("{}▏", shown_in_line(&menu.typed))
        } else {
            String::new()
        };
        let keys = if part.columns < 50 {
            "esc"
        } else {
            "enter choose   esc close"
        };
        let head = format!("{} {typed}", self.theme.strong.paint(&menu.title));
        let keys = self.theme.muted.paint(keys);
        part.line(&ends(&head, &keys, part.columns, Style::new()));
    }

    fn entry_row(&self, entry: &Entry, is_chosen: bool, columns: usize) -> String {
        let (sign, ground) = if is_chosen {
            ("› ", self.theme.raised)
        } else {
            ("  ", Style::new())
        };
        let label = shown_in_line(&entry.label);
        let left = if entry.says.is_empty() {
            ground.paint(&format!("{sign}{label}"))
        } else {
            let says = self.theme.muted.inherit(ground);
            let says = says.paint(&shown_in_line(&entry.says));
            format!("{}{says}", ground.paint(&format!("{sign}{label:<14}")))
        };
        let right = self.theme.muted.inherit(ground);
        let right = right.paint(&shown_in_line(&entry.detail));
        ends(&left, &right, columns, ground)
    }
}

/// One row of answers; each can be clicked.
fn answer_row(row: Vec<(String, Answer)>, theme: &Theme, part: &mut Part) {
    let (mut labels, mut at) = (Vec::new(), 0);
    for (label, answer) in row {
        let end = at + label.len();
        let click = (part.lines.len(), at, end, Click::Answer(answer));
        part.clicks.push(click);
        at = end + 2;
        let style = if answer == Answer::Decline {
            theme.bad
        } else {
            theme.good
        };
        labels.push(style.paint(&label));
    }
    part.line(&labels.join("  "));
}

/// The answers with their keys, in as few rows as `columns` allow: none is
/// ever cut short.
fn answers(lasting: bool, columns: usize) -> Vec<Vec<(String, Answer)>> {
    let all = [
        ("[y Allow once]", "[y Once]", Answer::Once),
        ("[a Allow for this session]", "[a Session]", Answer::Session),
        ("[n Decline]", "[n Decline]", Answer::Decline),
    ];
    let offered = all.iter().filter(|a| lasting || a.2 != Answer::Session);
    let long: Vec<_> = offered.clone().map(|a| (a.0.to_owned(), a.2)).collect();
    let short: Vec<_> = offered.map(|a| (a.1.to_owned(), a.2)).collect();
    let fits =
        |row: &[(String, Answer)]| row.iter().map(|a| a.0.len() + 2).sum::<usize>() <= columns + 2;
    if fits(&long) {
        vec![long]
    } else if fits(&short) {
        vec![short]
    } else {
        short.into_iter().map(|a| vec![a]).collect()
    }
}
