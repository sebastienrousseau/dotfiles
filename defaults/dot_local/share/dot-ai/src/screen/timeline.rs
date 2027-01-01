// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The conversation in lines: the person's messages at the right, the answers
//! at the left, and the work between them folded into one line once done.

use super::markdown;
use super::rich::{cut, ends, fill, flow, shown, shown_in_line, span};
use super::theme::Theme;
use crate::changes::File;
use crate::provider::{Kind, Progress, Tool};
use crate::threads::Item;
use petitcarnets::style::width;
use std::collections::HashSet;

/// How many lines of a tool's output, or files of a card, are shown.
const SHOWN: usize = 20;

/// What a click on a row does.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Action {
    /// Shows or hides the work of the turn, or the output of the tool, at
    /// this item.
    Fold(usize),
    /// Shows the changes at this item, from this file on.
    Diff(usize, usize),
}

/// One row.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Row {
    /// The line, painted.
    pub text: String,
    /// What a click on it does.
    pub action: Option<Action>,
}

fn row(text: impl Into<String>) -> Row {
    Row {
        text: text.into(),
        action: None,
    }
}

/// How the rows are drawn.
#[derive(Debug, Clone, Copy)]
pub struct Look<'a> {
    /// How wide.
    pub columns: usize,
    /// In which colours.
    pub theme: &'a Theme,
    /// The items whose fold is open.
    pub open: &'a HashSet<usize>,
    /// For the turn that runs: its sign, and its seconds if they are counted.
    pub running: Option<(&'a str, Option<u64>)>,
}

/// The rows of a conversation. Those of turns that are over are kept, so that
/// a long thread costs no more to draw than its last turn.
#[derive(Debug, Default)]
pub struct Timeline {
    rows: Vec<Row>,
    /// Items and rows that cannot change any more.
    kept: (usize, usize),
}

impl Timeline {
    /// Forgets what is kept: after a fold, a new width or theme, or another
    /// thread.
    pub fn clear(&mut self) {
        *self = Self::default();
    }

    /// Draws what has changed.
    pub fn draw(&mut self, items: &[Item], look: Look<'_>) {
        self.rows.truncate(self.kept.1);
        while self.kept.0 < items.len() {
            let from = self.kept.0;
            let next = items[from + 1..]
                .iter()
                .position(|i| matches!(i, Item::User(_)));
            let to = next.map_or(items.len(), |n| from + 1 + n);
            let last = to == items.len();
            let running = if last { look.running } else { None };
            turn(
                &items[from..to],
                from,
                Look { running, ..look },
                &mut self.rows,
            );
            if last {
                return;
            }
            self.kept = (to, self.rows.len());
        }
    }

    /// Adds what a tool says while it waits, until the next drawing.
    pub fn tell(&mut self, words: &str, look: Look<'_>) {
        let lines = flow(&[span(shown(words), look.theme.muted)], look.columns);
        self.rows.extend(lines.into_iter().map(row));
        self.rows.push(row(""));
    }

    /// The rows.
    #[must_use]
    pub fn rows(&self) -> &[Row] {
        &self.rows
    }
}

/// `seconds` as a person says it.
#[must_use]
pub fn duration(seconds: u64) -> String {
    match (seconds / 3600, seconds / 60 % 60, seconds % 60) {
        (0, 0, s) => format!("{s}s"),
        (0, m, s) => format!("{m}m {s}s"),
        (h, m, _) => format!("{h}h {m}m"),
    }
}

/// One message and all that came of it; `at` is the place of its first item.
fn turn(items: &[Item], at: usize, look: Look<'_>, out: &mut Vec<Row>) {
    let work = |i: &Item| matches!(i, Item::Tool(_) | Item::Thought(_));
    let begin = usize::from(matches!(items.first(), Some(Item::User(_))));
    let end = items.iter().rposition(work).map_or(begin, |last| last + 1);
    each(&items[..begin], at, look, out);
    let theme = look.theme;
    if let Some((sign, seconds)) = look.running {
        each(&items[begin..], at + begin, look, out);
        let label = seconds.map_or_else(
            || "Working".to_owned(),
            |s| format!("Working for {}", duration(s)),
        );
        let line = format!("{} {}", theme.accent.paint(sign), theme.muted.paint(&label));
        out.extend([row(line), row("")]);
        return;
    }
    if end > begin {
        let took = items.iter().find_map(|i| {
            if let Item::Worked(s) = i {
                Some(*s)
            } else {
                None
            }
        });
        let label = took.map_or("Worked".to_owned(), |s| {
            format!("Worked for {}", duration(s))
        });
        let open = look.open.contains(&at);
        let sign = if open { "⌄" } else { "›" };
        let line = theme
            .muted
            .paint(&cut(&format!("{label} {sign}"), look.columns));
        out.push(Row {
            text: line,
            action: Some(Action::Fold(at)),
        });
        out.push(row(theme.rule.paint(&"─".repeat(look.columns))));
        if open {
            each(&items[begin..end], at + begin, look, out);
        } else {
            // What is said to the person, such as why the agent was stopped,
            // is no work, even when a last tool comes after it.
            let said = |i: &&Item| matches!(i, Item::Note(_));
            let said: Vec<Item> = items[begin..end].iter().filter(said).cloned().collect();
            each(&said, at + begin, look, out);
        }
    }
    each(&items[end..], at + end, look, out);
}

fn each(items: &[Item], at: usize, look: Look<'_>, out: &mut Vec<Row>) {
    for (i, item) in items.iter().enumerate() {
        let theme = look.theme;
        match item {
            Item::User(text) => bubble(text, look, out),
            Item::Agent(text) => {
                let lines = markdown::lines(&shown(text), look.columns, theme);
                out.extend(lines.into_iter().map(row));
                out.push(row(""));
            }
            Item::Thought(text) => {
                let lines = flow(
                    &[span(shown(text).trim(), theme.muted.italic(true))],
                    look.columns,
                );
                out.extend(lines.into_iter().map(row));
                out.push(row(""));
            }
            Item::Tool(tool) => {
                tool_rows(tool, at + i, look, out);
                if !matches!(items.get(i + 1), Some(Item::Tool(_))) {
                    out.push(row(""));
                }
            }
            Item::Changes(_, _, files) => card(files, at + i, look, out),
            Item::Note(text) => {
                let lines = flow(&[span(shown(text), theme.warning)], look.columns);
                out.extend(lines.into_iter().map(row));
                out.push(row(""));
            }
            Item::Worked(_) => {}
        }
    }
}

/// The person's message: on raised ground, at the right.
fn bubble(text: &str, look: Look<'_>, out: &mut Vec<Row>) {
    let theme = look.theme;
    let most = (look.columns * 3 / 4)
        .max(look.columns.min(20))
        .saturating_sub(4);
    let lines = flow(&[span(shown(text).trim_end(), theme.raised)], most);
    let wide = lines.iter().map(|l| width(l)).max().unwrap_or(0) + 4;
    let left = " ".repeat(look.columns.saturating_sub(wide));
    for line in lines {
        let line = format!("{}{line}", theme.raised.paint("  "));
        out.push(row(format!("{left}{}", fill(&line, wide, theme.raised))));
    }
    out.push(row(""));
}

const fn verb(kind: Kind) -> &'static str {
    match kind {
        Kind::Read => "Read ",
        Kind::Edit => "Edit ",
        Kind::Run => "Run ",
        Kind::Fetch => "Fetch ",
        Kind::Other => "",
    }
}

fn tool_rows(tool: &Tool, at: usize, look: Look<'_>, out: &mut Vec<Row>) {
    let theme = look.theme;
    let sign = match (tool.progress, look.running) {
        (Progress::Running, Some((sign, _))) => theme.accent.paint(sign),
        (Progress::Failed, _) => theme.bad.paint("✗"),
        _ => theme.good.paint("✓"),
    };
    let verb = verb(tool.kind);
    let title = theme
        .muted
        .paint(&format!("{verb}{}", shown_in_line(&tool.title)));
    let action = (!tool.output.trim().is_empty()).then_some(Action::Fold(at));
    out.push(Row {
        text: cut(&format!("{sign} {title}"), look.columns),
        action,
    });
    if action.is_none() || !look.open.contains(&at) {
        return;
    }
    let output = shown(tool.output.trim_end());
    let lines: Vec<&str> = output.lines().collect();
    let skipped = lines.len().saturating_sub(SHOWN);
    let more = (skipped > 0).then(|| format!("… {skipped} lines before"));
    let lines = more
        .as_deref()
        .into_iter()
        .chain(lines[skipped..].iter().copied());
    for line in lines {
        let line = cut(line, look.columns.saturating_sub(4));
        out.push(row(fill(
            &theme.raised.paint(&format!("  {line}")),
            look.columns,
            theme.raised,
        )));
    }
}

/// "+71 −2".
#[must_use]
pub fn counts(added: u64, removed: u64, theme: &Theme) -> String {
    let (added, removed) = (format!("+{added}"), format!("−{removed}"));
    format!("{} {}", theme.good.paint(&added), theme.bad.paint(&removed))
}

/// The files a turn changed.
fn card(files: &[File], at: usize, look: Look<'_>, out: &mut Vec<Row>) {
    let theme = look.theme;
    let sum = |count: fn(&File) -> u64| files.iter().map(count).sum();
    let word = if files.len() == 1 { "file" } else { "files" };
    let head = theme
        .strong
        .paint(&format!("{} changed {word}", files.len()));
    let all = counts(sum(|f| f.added), sum(|f| f.removed), theme);
    let line = ends(
        &format!("{head}  {all}"),
        &theme.accent.paint("Open diff"),
        look.columns,
        theme.text,
    );
    out.push(Row {
        text: line,
        action: Some(Action::Diff(at, 0)),
    });
    for (i, file) in files.iter().take(SHOWN).enumerate() {
        let path = format!("  {}", shown_in_line(&file.path));
        let line = ends(
            &path,
            &counts(file.added, file.removed, theme),
            look.columns,
            theme.text,
        );
        out.push(Row {
            text: line,
            action: Some(Action::Diff(at, i)),
        });
    }
    if files.len() > SHOWN {
        let more = format!("  … and {} more", files.len() - SHOWN);
        out.push(Row {
            text: theme.muted.paint(&cut(&more, look.columns)),
            action: Some(Action::Diff(at, SHOWN)),
        });
    }
    out.push(row(""));
}

#[cfg(test)]
mod tests;
