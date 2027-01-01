// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A long text over the conversation: a diff, help, or all of a question.

use super::Screen;
use super::act::line_style;
use super::frame::Part;
use super::layout::Layout;
use super::rich::{ends, flow, shown, shown_in_line, span};
use super::theme::Theme;
use petitcarnets::style::{Style, width};

pub(super) struct Page {
    pub title: String,
    text: String,
    /// Whether it is the question that the thread waits on.
    is_question: bool,
    /// The text as it fits the window: a line that is longer goes on in the
    /// next, so that nothing is out of sight at its end.
    pub lines: Vec<String>,
    pub from: usize,
}

impl Page {
    fn fold(&mut self, columns: usize, theme: &Theme) {
        self.lines.clear();
        for line in self.text.lines() {
            let style = line_style(line, theme);
            if width(line) <= columns {
                self.lines.push(style.paint(line));
            } else {
                self.lines.extend(flow(&[span(line, style)], columns));
            }
        }
    }
}

impl Screen {
    pub(super) fn show_page(&mut self, title: &str, text: &str) {
        self.open_page(title, text, false);
    }

    /// The same; `is_question` for all of what the agent asks.
    pub(super) fn open_page(&mut self, title: &str, text: &str, is_question: bool) {
        // What is a month old was cleared away.
        let text = if text.is_empty() {
            "These changes are no longer kept."
        } else {
            text
        };
        self.page = Some(Page {
            title: shown_in_line(title),
            text: shown(text),
            is_question,
            lines: Vec::new(),
            from: 0,
        });
        self.fold_page();
    }

    /// Fits the page to the window and the theme.
    pub(super) fn fold_page(&mut self) {
        let columns = Layout::columns(self).main.saturating_sub(2);
        let theme = self.theme;
        let Some(page) = &mut self.page else { return };
        let was = page.lines.len().max(1);
        page.fold(columns, &theme);
        let from = page.from * page.lines.len() / was;
        self.turn_to(from);
    }

    /// How many lines of a page are in sight.
    fn page_rows(&self) -> usize {
        let rows = usize::from(self.size.height);
        rows.saturating_sub(Layout::columns(self).head + 2).max(1)
    }

    /// Has the page begin at the line `from`, or at the last that fills it.
    /// Who has seen the end of a question has read it.
    fn turn_to(&mut self, from: usize) {
        let rows = self.page_rows();
        let Some(page) = &mut self.page else { return };
        let last = page.lines.len().saturating_sub(rows);
        page.from = from.min(last);
        self.asked.opened |= page.is_question && page.from == last;
    }

    pub(super) fn page_key(&mut self, name: &str) {
        let rows = self.page_rows();
        let Some(page) = &self.page else { return };
        let (from, all) = (page.from, page.lines.len());
        self.turn_to(match name {
            "up" | "k" => from.saturating_sub(1),
            "down" | "j" => from + 1,
            "pgup" | "b" => from.saturating_sub(rows),
            "pgdown" | "space" => from + rows,
            "home" | "g" => 0,
            "end" | "G" | "shift+g" => all,
            "esc" | "enter" | "q" | "v" => {
                self.page = None;
                return;
            }
            // A slip does not close it: the next Esc would stop the agent.
            _ => from,
        });
    }

    pub(super) fn page_part(&self, part: &mut Part) {
        let theme = &self.theme;
        let Some(page) = &self.page else { return };
        let all = page.lines.len();
        let end = (page.from + self.page_rows()).min(all);
        let place = theme.muted.paint(&format!("{end} of {all} "));
        let title = format!(" {}", theme.strong.paint(&page.title));
        part.line(&ends(&title, &place, part.columns, Style::new()));
        for line in &page.lines[page.from.min(end)..end] {
            part.line(&format!(" {line}"));
        }
        part.fit(usize::from(self.size.height).saturating_sub(1));
        let keys = if page.is_question && !self.asked.opened {
            // A yes to it counts from there.
            " ↑↓ scroll   G end, to allow   esc back"
        } else {
            " ↑↓ scroll   esc back"
        };
        part.line(&theme.muted.paint(keys));
    }
}
