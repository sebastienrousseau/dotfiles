// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The whole picture: where each part goes, and what a click on it means.

use super::commands::Command;
use super::layout::Layout;
use super::rich::{cut, ends, fill, flow, shown_in_line, span};
use super::sidebar::age;
use super::timeline::{Action, counts};
use super::{Focus, Screen};
use crate::decide;
use crate::provider::Answer;
use crate::threads::Item;
use petitcarnets::style::{Style, width};

/// What a click means.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum Click {
    Thread(String),
    Row(Action),
    Answer(Answer),
    /// Shows all of the question.
    Question,
    Command(Command),
    /// Chooses this entry of the menu.
    Entry(usize),
    Composer,
}

/// Row, first column, column after the last, and what a click there means.
type Spot = (usize, usize, usize, Click);

/// Lines of one width, and what a click on some of them means.
pub(super) struct Part {
    pub columns: usize,
    pub lines: Vec<String>,
    pub clicks: Vec<Spot>,
}

impl Part {
    pub const fn new(columns: usize) -> Self {
        Self {
            columns,
            lines: Vec::new(),
            clicks: Vec::new(),
        }
    }

    pub fn line(&mut self, line: &str) {
        self.lines
            .push(fill(&cut(line, self.columns), self.columns, Style::new()));
    }

    /// A line that is one thing to click on.
    pub fn click(&mut self, line: &str, click: Click) {
        self.clicks.push((self.lines.len(), 0, self.columns, click));
        self.line(line);
    }

    /// Adds the lines of `other`, `indent` columns in.
    pub fn add(&mut self, other: Self, indent: usize) {
        let from = self.lines.len();
        for (row, start, end, click) in other.clicks {
            self.clicks
                .push((from + row, indent + start, indent + end, click));
        }
        for line in other.lines {
            self.line(&format!("{}{line}", " ".repeat(indent)));
        }
    }

    /// Adds the lines of `other` from the row `from` on.
    pub fn add_from(&mut self, mut other: Self, from: usize) {
        other.lines.drain(..from.min(other.lines.len()));
        other.clicks.retain(|c| c.0 >= from);
        for click in &mut other.clicks {
            click.0 -= from;
        }
        self.add(other, 0);
    }

    /// Exactly `rows` lines.
    fn fit(&mut self, rows: usize) {
        self.lines.truncate(rows);
        while self.lines.len() < rows {
            self.line("");
        }
    }
}

/// What is drawn.
pub(super) struct Frame {
    pub lines: Vec<String>,
    pub cursor: Option<(u16, u16)>,
    clicks: Vec<Spot>,
}

impl Frame {
    /// What a click there means: of two parts, the one drawn last.
    pub fn click_at(&self, x: usize, y: usize) -> Option<Click> {
        let hit = |(row, start, end, _): &&(usize, usize, usize, Click)| {
            *row == y && (*start..*end).contains(&x)
        };
        self.clicks.iter().rev().find(hit).map(|c| c.3.clone())
    }
}

/// Whether the window is large enough to show anything.
pub(super) fn has_room(screen: &Screen) -> bool {
    decide::has_room(screen.size.width.into(), screen.size.height.into())
}

/// The parts beside each other, with `rule` between them.
fn beside(parts: Vec<Part>, rows: usize, rule: &str) -> (Vec<String>, Vec<Spot>) {
    let mut lines = vec![String::new(); rows];
    let (mut clicks, mut at) = (Vec::new(), 0);
    for (i, mut part) in parts.into_iter().enumerate() {
        part.fit(rows);
        for (line, text) in lines.iter_mut().zip(&part.lines) {
            if i > 0 {
                line.push_str(rule);
            }
            line.push_str(text);
        }
        at += usize::from(i > 0);
        let moved = |(row, from, to, c)| (row, at + from, at + to, c);
        clicks.extend(part.clicks.into_iter().map(moved));
        at += part.columns;
    }
    (lines, clicks)
}

pub(super) fn draw(screen: &Screen) -> Frame {
    let (all, rows) = (
        usize::from(screen.size.width),
        usize::from(screen.size.height),
    );
    if !has_room(screen) {
        // The second line says how to leave, since no other key is shown.
        let told = ["Make the window larger", "ctrl+c quits"];
        return Frame {
            lines: told.iter().take(rows).map(|line| cut(line, all)).collect(),
            cursor: None,
            clicks: Vec::new(),
        };
    }
    let layout = Layout::of(screen);
    let mut parts = Vec::new();
    let mut cursor = None;
    let mut left = 0;
    if layout.sidebar > 0 {
        parts.push(screen.sidebar_part(layout.sidebar, rows));
        left = layout.sidebar + 1;
    }
    if layout.main > 0 {
        let (main, at) = main_part(screen, layout);
        cursor = at.map(|(x, y)| (left + x, y));
        parts.push(main);
    }
    if layout.panel > 0 {
        parts.push(panel_part(screen, layout.panel));
    }
    let (lines, clicks) = beside(parts, rows, &screen.theme.rule.paint("│"));
    let small = |n: usize| u16::try_from(n).unwrap_or(u16::MAX);
    Frame {
        lines,
        cursor: cursor.map(|(x, y)| (small(x), small(y))),
        clicks,
    }
}

/// The rows of the conversation that are in sight.
fn conversation(screen: &Screen, layout: Layout, part: &mut Part) {
    let rows = screen.timeline.rows();
    if rows.is_empty() {
        return greeting(screen, layout, part);
    }
    let margin = layout.margin();
    let end = rows.len().saturating_sub(screen.up);
    let from = end.saturating_sub(layout.rows);
    for row in &rows[from..end] {
        if let Some(action) = row.action {
            let to = margin + layout.text;
            let click = (part.lines.len(), margin, to, Click::Row(action));
            part.clicks.push(click);
        }
        part.line(&format!("{}{}", " ".repeat(margin), row.text));
    }
}

fn main_part(screen: &Screen, layout: Layout) -> (Part, Option<(usize, usize)>) {
    let mut part = Part::new(layout.main);
    let margin = layout.margin();
    header(screen, layout, &mut part);
    if screen.page.is_some() {
        page(screen, layout, &mut part);
        return (part, None);
    }
    conversation(screen, layout, &mut part);
    part.fit(layout.head + layout.rows);
    let (lower, cursor) = screen.lower_part(layout);
    let cursor = cursor.map(|(x, y)| (margin + x, part.lines.len() + y));
    part.add(lower, margin);
    // Where the window is low there is no row for it, and it is cut off.
    footer(screen, margin, &mut part);
    (part, cursor)
}

fn header(screen: &Screen, layout: Layout, part: &mut Part) {
    let theme = &screen.theme;
    let head = &screen.talk().head;
    let title = if head.title.is_empty() {
        "New thread"
    } else {
        &head.title
    };
    let plain = shown_in_line;
    let left = format!(
        " {} {}{}{}",
        theme.badge(head.project(), Style::new()),
        theme.muted.paint(&plain(head.project())),
        theme.muted.paint(" / "),
        theme.strong.paint(&plain(title))
    );
    let others = (layout.sidebar == 0).then(|| others(screen)).flatten();
    if screen.up > 0 {
        let below = theme.accent.paint(&format!("↓ {} below ", screen.up));
        part.line(&ends(&left, &below, part.columns, Style::new()));
    } else if let Some(others) = others {
        let line = ends(&left, &others, part.columns, Style::new());
        let from = part.columns.saturating_sub(width(&others));
        part.clicks
            .push((0, from, part.columns, Click::Command(Command::Threads)));
        part.line(&line);
    } else {
        part.line(&ends(&left, "", part.columns, Style::new()));
    }
    if !layout.is_low() {
        part.line(&theme.rule.paint(&"─".repeat(part.columns)));
        part.line("");
    }
}

/// What the other threads want, where their list is not shown.
fn others(screen: &Screen) -> Option<String> {
    let here = &screen.talk().head.id;
    let others = screen.live.iter().filter(|l| l.talk.head.id != *here);
    let wishes = others.map(|l| decide::urgency(l.talk.state as u8, l.unseen));
    let theme = &screen.theme;
    let words = [
        (decide::AN_ANSWER, theme.warning, "waiting"),
        (decide::A_FAILURE, theme.bad, "failed"),
        (decide::A_RESULT, theme.good, "done"),
        (decide::PATIENCE, theme.accent, "working"),
    ];
    words.iter().find_map(|(wish, style, word)| {
        let count = wishes.clone().filter(|w| w == wish).count();
        (count > 0).then(|| style.paint(&format!("{count} {word} ")))
    })
}

fn greeting(screen: &Screen, layout: Layout, part: &mut Part) {
    let theme = &screen.theme;
    let project = shown_in_line(screen.talk().head.project());
    let mut say = vec![(format!("What should we build in {project}?"), theme.strong)];
    if screen.world.agents.is_empty() {
        let none = "No agent is installed. Install one with: dot ai install claude";
        say.push((none.to_owned(), theme.warning));
    }
    for _ in 0..(layout.rows / 2).saturating_sub(1) {
        part.line("");
    }
    let say = say
        .iter()
        .flat_map(|(text, style)| flow(&[span(text.clone(), *style)], layout.text));
    for line in say {
        let left = part.columns.saturating_sub(width(&line)) / 2;
        part.line(&format!("{}{line}", " ".repeat(left)));
    }
}

fn page(screen: &Screen, layout: Layout, part: &mut Part) {
    let theme = &screen.theme;
    let Some(page) = &screen.page else { return };
    let rows = usize::from(screen.size.height);
    let fit = rows.saturating_sub(layout.head + 2);
    let end = (page.from + fit).min(page.lines.len());
    let place = theme
        .muted
        .paint(&format!("{end} of {} ", page.lines.len()));
    let title = format!(" {}", theme.strong.paint(&page.title));
    part.line(&ends(&title, &place, part.columns, Style::new()));
    for line in &page.lines[page.from.min(end)..end] {
        part.line(&format!(" {line}"));
    }
    part.fit(rows - 1);
    part.line(&theme.muted.paint(" ↑↓ scroll   esc back"));
}

pub(super) fn footer(screen: &Screen, margin: usize, part: &mut Part) {
    let theme = &screen.theme;
    let lead = " ".repeat(margin);
    if !screen.notice.is_empty() {
        let notice = shown_in_line(&screen.notice);
        return part.line(&format!("{lead} {}", theme.warning.paint(&notice)));
    }
    let hints: &[&str] = match (screen.talk().is_busy(), screen.focus) {
        (_, Focus::Threads) => &["↑↓ choose", "enter open", "space look", "esc back"],
        _ if screen.looking => &["esc back to the list", "enter send"],
        (true, _) => &["esc stop", "/ commands", "← agents"],
        (false, _) => &["enter send", "/ commands", "← agents", "? help"],
    };
    // Whole hints only: half a hint helps nobody.
    let mut line = lead;
    for hint in hints {
        if width(&line) + width(hint) + 3 > part.columns {
            break;
        }
        line = format!("{line} {}  ", theme.muted.paint(hint));
    }
    part.click(&line, Click::Command(Command::Threads));
}

/// The project of the thread, and what can be done with it.
pub(super) fn panel_part(screen: &Screen, columns: usize) -> Part {
    let theme = &screen.theme;
    let talk = screen.talk();
    let mut part = Part::new(columns);
    let label = |name: &str, value: &str| {
        let value = shown_in_line(value);
        format!(" {} {value}", theme.muted.paint(&format!("{name:<8}")))
    };
    part.line("");
    part.line(&label("Folder", talk.head.project()));
    if !talk.head.branch.is_empty() {
        part.line(&label("Branch", &talk.head.branch));
    }
    part.line(&label("Agent", &talk.head.agent));
    if let Some((used, size)) = talk.context.filter(|c| c.1 > 0) {
        part.line(&label(
            "Context",
            &format!("{}% of {}k", decide::percent(used, size), size / 1000),
        ));
    }
    if let Some((name, usage)) = screen.usage_line() {
        part.line(&label(name, &usage));
    }
    if talk.head.updated > 0 {
        part.line(&label(
            "Active",
            &age((screen.world.now)().saturating_sub(talk.head.updated)),
        ));
    }
    part.line("");
    let files = talk.items.iter().filter_map(|i| {
        if let Item::Changes(_, _, f) = i {
            Some(f)
        } else {
            None
        }
    });
    let (added, removed) = files
        .flatten()
        .fold((0, 0), |(a, r), f| (a + f.added, r + f.removed));
    if screen.offers(Command::Diff) {
        let line = ends(
            &theme.accent.paint(" Changes"),
            &counts(added, removed, theme),
            columns - 1,
            Style::new(),
        );
        part.click(&line, Click::Command(Command::Diff));
    }
    for command in [Command::Commit, Command::Push, Command::PullRequest] {
        if screen.offers(command) {
            part.click(
                &theme.accent.paint(&format!(" {}", command.row().says)),
                Click::Command(command),
            );
        }
    }
    part
}
