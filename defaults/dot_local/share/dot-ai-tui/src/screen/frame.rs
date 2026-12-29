// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The whole picture: where each part goes, and what a click on it means.

use super::commands::Command;
use super::rich::{cut, ends, fill, shown};
use super::sidebar::age;
use super::timeline::{Action, counts};
use super::{Focus, Screen};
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

/// Lines of one width, and what a click on some of them means.
pub(super) struct Part {
    pub columns: usize,
    pub lines: Vec<String>,
    /// Row, first column, column after the last.
    pub clicks: Vec<(usize, usize, usize, Click)>,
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

    /// Exactly `rows` lines.
    fn fit(&mut self, rows: usize) {
        self.lines.truncate(rows);
        while self.lines.len() < rows {
            self.line("");
        }
    }
}

/// How the columns are shared.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct Layout {
    /// The list of threads, or 0.
    pub sidebar: usize,
    /// The conversation, or 0 when the list takes all.
    pub main: usize,
    /// The panel, or 0.
    pub panel: usize,
    /// The text in the conversation, in the middle of `main`.
    pub text: usize,
    /// The rows of the conversation.
    pub rows: usize,
}

/// A line longer than this is hard to follow.
const TEXT: usize = 100;
const SIDEBAR: usize = 32;
const PANEL: usize = 34;

impl Layout {
    pub fn of(screen: &Screen) -> Self {
        let mut layout = Self::columns(screen);
        if layout.main > 0 {
            let below = screen.lower_part(layout.text).0.lines.len();
            layout.rows = usize::from(screen.size.height).saturating_sub(below + 3);
        }
        layout
    }

    fn columns(screen: &Screen) -> Self {
        let all = usize::from(screen.size.width);
        let mut layout = Self {
            sidebar: 0,
            main: all,
            panel: 0,
            text: 0,
            rows: 0,
        };
        if screen.panes.sidebar && all >= 90 {
            layout.sidebar = SIDEBAR;
            layout.main = all - SIDEBAR - 1;
        } else if screen.focus == Focus::Threads {
            return Self {
                sidebar: all,
                main: 0,
                ..layout
            };
        }
        if screen.panes.panel && layout.main >= 90 + PANEL {
            layout.panel = PANEL;
            layout.main -= PANEL + 1;
        }
        layout.text = layout.main.saturating_sub(4).clamp(1, TEXT);
        layout
    }

    fn margin(self) -> usize {
        self.main.saturating_sub(self.text) / 2
    }
}

/// What is drawn.
pub(super) struct Frame {
    pub lines: Vec<String>,
    pub cursor: Option<(u16, u16)>,
    clicks: Vec<(usize, usize, usize, Click)>,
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

pub(super) fn draw(screen: &Screen) -> Frame {
    let (all, rows) = (
        usize::from(screen.size.width),
        usize::from(screen.size.height),
    );
    if all < 24 || rows < 10 {
        let line = cut("Make the window larger", all);
        return Frame {
            lines: vec![line],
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
    let rule = screen.theme.muted.paint("│");
    let mut lines = vec![String::new(); rows];
    let (mut clicks, mut at) = (Vec::new(), 0);
    for (i, mut part) in parts.into_iter().enumerate() {
        part.fit(rows);
        for (line, text) in lines.iter_mut().zip(&part.lines) {
            if i > 0 {
                line.push_str(&rule);
            }
            line.push_str(text);
        }
        at += usize::from(i > 0);
        clicks.extend(
            part.clicks
                .into_iter()
                .map(|(row, from, to, c)| (row, at + from, at + to, c)),
        );
        at += part.columns;
    }
    let small = |n: usize| u16::try_from(n).unwrap_or(u16::MAX);
    Frame {
        lines,
        cursor: cursor.map(|(x, y)| (small(x), small(y))),
        clicks,
    }
}

fn main_part(screen: &Screen, layout: Layout) -> (Part, Option<(usize, usize)>) {
    let mut part = Part::new(layout.main);
    let margin = layout.margin();
    header(screen, &mut part);
    if screen.page.is_some() {
        page(
            screen,
            usize::from(screen.size.height).saturating_sub(2),
            &mut part,
        );
        return (part, None);
    }
    let rows = screen.timeline.rows();
    if rows.is_empty() {
        greeting(screen, layout, &mut part);
    } else {
        let end = rows.len().saturating_sub(screen.up);
        let from = end.saturating_sub(layout.rows);
        for row in &rows[from..end] {
            if let Some(action) = row.action {
                part.clicks.push((
                    part.lines.len(),
                    margin,
                    margin + layout.text,
                    Click::Row(action),
                ));
            }
            part.line(&format!("{}{}", " ".repeat(margin), row.text));
        }
    }
    part.fit(2 + layout.rows);
    let (lower, cursor) = screen.lower_part(layout.text);
    let cursor = cursor.map(|(x, y)| (margin + x, part.lines.len() + y));
    part.add(lower, margin);
    footer(screen, margin, &mut part);
    (part, cursor)
}

fn header(screen: &Screen, part: &mut Part) {
    let theme = &screen.theme;
    let head = &screen.talk().head;
    let project = head.folder.rsplit('/').next().unwrap_or_default();
    let title = if head.title.is_empty() {
        "New thread"
    } else {
        &head.title
    };
    let plain = |text: &str| shown(text).replace('\n', " ");
    let left = format!(
        " {}{}{}",
        theme.muted.paint(&plain(project)),
        theme.muted.paint(" / "),
        theme.strong.paint(&plain(title))
    );
    let right = if screen.up > 0 {
        theme.accent.paint(&format!("↓ {} below ", screen.up))
    } else {
        String::new()
    };
    part.line(&ends(&left, &right, part.columns, Style::new()));
    part.line(&theme.muted.paint(&"─".repeat(part.columns)));
}

fn greeting(screen: &Screen, layout: Layout, part: &mut Part) {
    let theme = &screen.theme;
    let folder = &screen.talk().head.folder;
    let project = shown(folder.rsplit('/').next().unwrap_or_default()).replace('\n', " ");
    let mut say = vec![
        theme
            .strong
            .paint(&format!("What should we build in {project}?")),
    ];
    if screen.world.agents.is_empty() {
        say.push(
            theme
                .warning
                .paint("No agent is installed. Install one with: dot ai install claude"),
        );
    }
    for _ in 0..(layout.rows / 2).saturating_sub(1) {
        part.line("");
    }
    for line in say {
        let left = part.columns.saturating_sub(width(&line)) / 2;
        part.line(&format!("{}{line}", " ".repeat(left)));
    }
}

fn page(screen: &Screen, rows: usize, part: &mut Part) {
    let theme = &screen.theme;
    let Some(page) = &screen.page else { return };
    let fit = rows.saturating_sub(2);
    let end = (page.from + fit).min(page.lines.len());
    let place = theme
        .muted
        .paint(&format!("{end} of {} ", page.lines.len()));
    let title = format!(" {}", theme.strong.paint(&page.title));
    part.line(&ends(&title, &place, part.columns, Style::new()));
    for line in &page.lines[page.from.min(end)..end] {
        part.line(&format!(" {line}"));
    }
    part.fit(2 + rows - 1);
    part.line(&theme.muted.paint(" ↑↓ scroll   esc back"));
}

fn footer(screen: &Screen, margin: usize, part: &mut Part) {
    let theme = &screen.theme;
    let lead = " ".repeat(margin);
    if !screen.notice.is_empty() {
        let notice = shown(&screen.notice).replace('\n', " ");
        return part.line(&format!("{lead} {}", theme.warning.paint(&notice)));
    }
    let hint = match (screen.talk().is_busy(), screen.focus) {
        (_, Focus::Threads) => " ↑↓ choose   enter open   esc back",
        (true, _) => " esc stop   ctrl+k commands   tab threads",
        (false, _) => " enter send   ctrl+k commands   tab threads   ctrl+n new",
    };
    part.click(
        &format!("{lead}{}", theme.muted.paint(hint)),
        Click::Command(Command::Threads),
    );
}

/// The project of the thread, and what can be done with it.
fn panel_part(screen: &Screen, columns: usize) -> Part {
    let theme = &screen.theme;
    let talk = screen.talk();
    let mut part = Part::new(columns);
    let label = |name: &str, value: &str| {
        let value = shown(value).replace('\n', " ");
        format!(" {} {value}", theme.muted.paint(&format!("{name:<8}")))
    };
    part.line("");
    part.line(&label(
        "Folder",
        talk.head.folder.rsplit('/').next().unwrap_or_default(),
    ));
    if !talk.head.branch.is_empty() {
        part.line(&label("Branch", &talk.head.branch));
    }
    part.line(&label("Agent", &talk.head.agent));
    if let Some((used, size)) = talk.context.filter(|c| c.1 > 0) {
        part.line(&label(
            "Context",
            &format!("{}% of {}k", (used * 100 / size).min(100), size / 1000),
        ));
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
                &theme.accent.paint(&format!(" {}", command.label())),
                Click::Command(command),
            );
        }
    }
    part
}
