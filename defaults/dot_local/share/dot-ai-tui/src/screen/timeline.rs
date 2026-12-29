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
    if let Some(Item::User(text)) = items.first() {
        bubble(text, look, out);
    }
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

fn tool_rows(tool: &Tool, at: usize, look: Look<'_>, out: &mut Vec<Row>) {
    let theme = look.theme;
    let sign = match (tool.progress, look.running) {
        (Progress::Running, Some((sign, _))) => theme.accent.paint(sign),
        (Progress::Failed, _) => theme.bad.paint("✗"),
        _ => theme.good.paint("✓"),
    };
    let verb = match tool.kind {
        Kind::Read => "Read ",
        Kind::Edit => "Edit ",
        Kind::Run => "Run ",
        Kind::Fetch => "Fetch ",
        Kind::Other => "",
    };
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
mod tests {
    use super::*;
    use petitcarnets::style::strip_ansi;

    fn tool(title: &str, progress: Progress, output: &str) -> Item {
        let (id, title, output) = ("t".to_owned(), title.to_owned(), output.to_owned());
        Item::Tool(Tool {
            id,
            kind: Kind::Run,
            title,
            output,
            progress,
        })
    }

    fn items() -> Vec<Item> {
        let file = |path: &str, added, removed| File {
            path: path.into(),
            added,
            removed,
        };
        vec![
            Item::User("Fix it".into()),
            Item::Agent("Looking.".into()),
            tool("make test", Progress::Done, "ok\nall passed"),
            Item::Agent("It **works**.".into()),
            Item::Changes(
                "a".into(),
                "b".into(),
                vec![file("src/a.rs", 70, 1), file("b.md", 1, 1)],
            ),
            Item::Worked(134),
        ]
    }

    fn drawn(items: &[Item], open: &[usize], running: Option<(&str, Option<u64>)>) -> Vec<String> {
        let (theme, open) = (Theme::plain(), open.iter().copied().collect());
        let mut t = Timeline::default();
        t.draw(
            items,
            Look {
                columns: 40,
                theme: &theme,
                open: &open,
                running,
            },
        );
        t.rows()
            .iter()
            .map(|r| strip_ansi(&r.text).trim_end().to_owned())
            .collect()
    }

    #[test]
    fn the_work_of_a_turn_that_is_over_is_one_line() {
        let shown = [
            "                                Fix it",
            "",
            "Worked for 2m 14s ›",
            "────────────────────────────────────────",
            "It works.",
            "",
            "2 changed files  +71 −2        Open diff",
            "  src/a.rs                        +70 −1",
            "  b.md                             +1 −1",
            "",
        ];
        assert_eq!(drawn(&items(), &[], None), shown);
    }

    #[test]
    fn an_opened_fold_shows_the_work_and_the_output() {
        let rows = drawn(&items(), &[0, 2], None);
        assert_eq!(
            rows[4..9],
            ["Looking.", "", "✓ Run make test", "  ok", "  all passed"]
        );
    }

    #[test]
    fn a_turn_that_runs_shows_each_step_as_it_comes() {
        let items = [Item::User("x".into()), tool("ls", Progress::Running, "")];
        let rows = drawn(&items, &[], Some(("*", Some(61))));
        assert_eq!(rows[2..], ["* Run ls", "", "* Working for 1m 1s", ""]);
    }

    #[test]
    fn rows_say_what_a_click_on_them_does() {
        let (theme, open) = (Theme::plain(), HashSet::from([0]));
        let mut t = Timeline::default();
        t.draw(
            &items(),
            Look {
                columns: 40,
                theme: &theme,
                open: &open,
                running: None,
            },
        );
        let actions: Vec<Action> = t.rows().iter().filter_map(|r| r.action).collect();
        assert_eq!(
            actions,
            [
                Action::Fold(0),
                Action::Fold(2),
                Action::Diff(4, 0),
                Action::Diff(4, 0),
                Action::Diff(4, 1)
            ]
        );
    }

    #[test]
    fn drawing_a_piece_at_a_time_gives_the_same_rows_as_all_at_once() {
        let all: Vec<Item> = [items(), items(), vec![Item::User("last".into())]].concat();
        let (theme, open) = (Theme::new(true, ""), HashSet::new());
        let look = Look {
            columns: 50,
            theme: &theme,
            open: &open,
            running: None,
        };
        let mut slowly = Timeline::default();
        for to in 0..=all.len() {
            slowly.draw(&all[..to], look);
        }
        let mut at_once = Timeline::default();
        at_once.draw(&all, look);
        assert_eq!(slowly.rows(), at_once.rows());
        assert_eq!(
            slowly.kept.0, 12,
            "the turns that are over are not drawn again"
        );
    }

    #[test]
    fn long_output_shows_its_end_and_says_what_is_left_out() {
        let output = (1..=25)
            .map(|n| n.to_string())
            .collect::<Vec<_>>()
            .join("\n");
        let rows = drawn(&[tool("x", Progress::Failed, &output)], &[0], None);
        assert!(
            rows.contains(&"  … 5 lines before".to_owned()) && rows.contains(&"  25".to_owned())
        );
        assert!(rows.iter().any(|r| r.starts_with('✗')) && !rows.contains(&"  5".to_owned()));
    }

    #[test]
    fn no_row_is_wider_than_asked() {
        let mut items = items();
        items.push(Item::User(
            "a long message with 日本語 and more of it".repeat(3),
        ));
        items.push(tool(
            &"long ".repeat(30),
            Progress::Done,
            &"wide ".repeat(30),
        ));
        items.push(Item::Thought("hm ".repeat(40)));
        items.push(Item::Note("no ".repeat(40)));
        let open: HashSet<usize> = (0..20).collect();
        for columns in 12..90 {
            let theme = Theme::new(true, "");
            let mut t = Timeline::default();
            t.draw(
                &items,
                Look {
                    columns,
                    theme: &theme,
                    open: &open,
                    running: None,
                },
            );
            for r in t.rows() {
                assert!(
                    width(&r.text) <= columns,
                    "{columns}: {:?}",
                    strip_ansi(&r.text)
                );
            }
        }
    }

    #[test]
    fn a_duration_reads_as_a_person_says_it() {
        assert_eq!([5, 134, 3720].map(duration), ["5s", "2m 14s", "1h 2m"]);
    }
}
