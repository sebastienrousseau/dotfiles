// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What stands below the conversation: the menu, the agent's question, what
//! waits, and the box to write in.

use super::frame::{Click, Part};
use super::menu::{Menu, SHOWN, Source};
use super::rich::{ends, flow, shown, span};
use super::{Command, Focus, Screen};
use crate::provider::{Answer, Kind, Question, accesses};
use petitcarnets::style::{Style, width};

impl Screen {
    /// The part, `columns` wide, and the cursor's place in it.
    pub(super) fn lower_part(&self, columns: usize) -> (Part, Option<(usize, usize)>) {
        let mut part = Part::new(columns);
        if let Some(menu) = &self.menu {
            self.menu_rows(menu, &mut part);
        }
        if let Some(question) = self.talk().questions.front() {
            self.question_rows(question, &mut part);
        }
        for text in &self.talk().queue {
            let text = shown(text).replace('\n', " ");
            part.line(&self.theme.muted.paint(&format!(" next: {text}")));
        }
        let cursor = self.box_rows(&mut part);
        (part, cursor)
    }

    fn box_rows(&self, part: &mut Part) -> Option<(usize, usize)> {
        let columns = part.columns;
        let active = self.focus == Focus::Composer;
        let edge = if active {
            self.theme.accent
        } else {
            self.theme.muted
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
            row(text, Click::Composer);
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
        let agent = title.map_or(head.agent.as_str(), |a| &a.title).to_owned();
        let model = self.talk().models.iter().find(|m| m.id == head.model);
        let model = model.map_or(head.model.as_str(), |m| &m.name);
        let model = if model.is_empty() {
            "Default model".to_owned()
        } else {
            shown(model)
        };
        let mut words = vec![(agent, Command::Agent), (model, Command::Model)];
        if !accesses(&head.agent).is_empty() {
            words.push((head.access.label().to_owned(), Command::Access));
        }
        words
    }

    /// The agent, model and access at the left, what Enter does at the right.
    fn settings(&self) -> (String, String) {
        let theme = &self.theme;
        let words = self.setting_words();
        let words: Vec<String> = words.iter().map(|(w, _)| theme.muted.paint(w)).collect();
        let talk = self.talk();
        let right = match (talk.is_busy(), self.composer.value().trim().is_empty()) {
            (true, true) => theme.bad.paint("■ stop"),
            (true, false) if !talk.steers() => theme.accent.paint("⏎ next"),
            (_, false) => theme.accent.paint("⏎ send"),
            (false, true) => String::new(),
        };
        (words.join(&theme.muted.paint(" · ")), right)
    }

    /// The question, with all of it to read, or how to.
    fn question_rows(&self, question: &Question, part: &mut Part) {
        let theme = &self.theme;
        let what = match question.kind {
            Kind::Run => "run a command",
            Kind::Edit => "change files",
            Kind::Read => "read",
            Kind::Fetch => "reach the network",
            Kind::Other => "use a tool",
        };
        let waiting = self.talk().questions.len();
        let count = if waiting > 1 {
            format!("1 of {waiting}")
        } else {
            String::new()
        };
        let head = theme
            .warning
            .bold(true)
            .paint(&format!("Approval needed: {what}"));
        part.line(&ends(
            &head,
            &theme.muted.paint(&count),
            part.columns,
            Style::new(),
        ));
        let text = if question.detail.is_empty() {
            &question.title
        } else {
            &question.detail
        };
        let lines = flow(
            &[span(shown(text), theme.text)],
            part.columns.saturating_sub(2),
        );
        let most = (usize::from(self.size.height) / 4).max(2);
        for line in lines.iter().take(most) {
            part.click(&format!("  {line}"), Click::Question);
        }
        if lines.len() > most {
            let more = format!("  … {} more lines: v shows all", lines.len() - most);
            part.click(&theme.warning.paint(&more), Click::Question);
        }
        let mut answers = vec![("y Allow once", Answer::Once, theme.good)];
        if question.lasting {
            answers.push(("a Allow for this session", Answer::Session, theme.good));
        }
        answers.push(("n Decline", Answer::Decline, theme.bad));
        let (mut line, mut at) = (String::new(), 0);
        for (label, answer, style) in answers {
            let label = format!("[{label}]");
            part.clicks.push((
                part.lines.len(),
                at,
                at + label.len(),
                Click::Answer(answer),
            ));
            at += label.len() + 2;
            line.push_str(&style.paint(&label));
            line.push_str("  ");
        }
        part.line(&line);
        part.line("");
    }

    fn menu_rows(&self, menu: &Menu, part: &mut Part) {
        let theme = &self.theme;
        let typed = if menu.source == Source::Own {
            format!("{}▏", shown(&menu.typed))
        } else {
            String::new()
        };
        let head = format!("{} {typed}", theme.strong.paint(menu.title));
        part.line(&ends(
            &head,
            &theme.muted.paint("enter choose   esc close"),
            part.columns,
            Style::new(),
        ));
        let found = menu.found();
        if found.is_empty() {
            let none = match (menu.title, menu.typed.is_empty()) {
                ("Model", false) => "  Enter uses this name",
                ("Files", _) if self.files.is_empty() => "  Reading the files…",
                _ => "  Nothing found",
            };
            part.line(&theme.muted.paint(none));
        }
        for (i, entry) in found.iter().enumerate().skip(menu.first()).take(SHOWN) {
            let chosen = i == menu.row;
            let ground = if chosen { theme.raised } else { Style::new() };
            let sign = if chosen { "› " } else { "  " };
            let left = ground.paint(&format!("{sign}{}", shown(&entry.label)));
            let right = theme.muted.inherit(ground).paint(&shown(&entry.detail));
            part.click(&ends(&left, &right, part.columns, ground), Click::Entry(i));
        }
        part.line("");
    }
}
