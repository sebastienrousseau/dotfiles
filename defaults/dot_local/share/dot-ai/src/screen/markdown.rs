// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Markdown as agents write it: headings, lists, tables, code, and the marks
//! inside a line. What it does not know, it shows as written.

use super::rich::{Span, cut, fill, flow, span};
use super::theme::Theme;
use petitcarnets::style::{Style, width};

/// `text` in lines of at most `columns`.
#[must_use]
pub fn lines(text: &str, columns: usize, theme: &Theme) -> Vec<String> {
    let mut out = Vec::new();
    let mut source = text.trim_end().lines().peekable();
    while let Some(line) = source.next() {
        let trimmed = line.trim_start();
        if let Some(fence) = fence(trimmed) {
            while let Some(code) = source.next_if(|l| !l.trim_start().starts_with(fence)) {
                out.push(code_line(code, columns, theme));
            }
            source.next();
        } else if is_row(trimmed) && source.peek().is_some_and(|l| is_rule_row(l)) {
            let mut rows = vec![cells(trimmed)];
            source.next();
            while let Some(row) = source.next_if(|l| is_row(l.trim_start())) {
                rows.push(cells(row.trim_start()));
            }
            table(&rows, columns, theme, &mut out);
        } else {
            block(line, columns, theme, &mut out);
        }
    }
    out
}

fn fence(line: &str) -> Option<&'static str> {
    ["```", "~~~"].into_iter().find(|f| line.starts_with(f))
}

fn code_line(code: &str, columns: usize, theme: &Theme) -> String {
    let code = cut(code, columns.saturating_sub(4));
    fill(
        &theme.raised.paint(&format!("  {code}")),
        columns,
        theme.raised,
    )
}

/// One line that is no code and no table.
fn block(line: &str, columns: usize, theme: &Theme, out: &mut Vec<String>) {
    let text = line.trim_start();
    let indent = (line.len() - text.len()).min(columns / 3);
    if let Some(heading) = heading(text) {
        return out.extend(flow(&inline(heading, theme.strong, theme), columns));
    }
    if is_rule(text) {
        return out.push(theme.rule.paint(&"─".repeat(columns)));
    }
    let (mark, rest, style) = marker(text, theme);
    let lead = indent + width(&mark);
    let flowed = flow(&inline(rest, style, theme), columns.saturating_sub(lead));
    for (i, line) in flowed.iter().enumerate() {
        let start = if i == 0 || mark.starts_with('│') {
            format!("{}{}", " ".repeat(indent), theme.muted.paint(&mark))
        } else {
            " ".repeat(lead)
        };
        out.push(if line.is_empty() && lead == 0 {
            String::new()
        } else {
            start + line
        });
    }
}

fn heading(text: &str) -> Option<&str> {
    let rest = text.trim_start_matches('#');
    let is_one = (1..=6).contains(&(text.len() - rest.len())) && rest.starts_with(' ');
    is_one.then(|| rest.trim())
}

/// Whether a line is only one of the marks that make a rule.
fn is_rule(text: &str) -> bool {
    let is_only = |mark: &str| text.replace(mark, "").trim().is_empty();
    text.len() >= 3 && ["-", "*", "_"].into_iter().any(is_only)
}

/// What stands before a list's item or a quote, and what follows it.
fn marker<'a>(text: &'a str, theme: &Theme) -> (String, &'a str, Style) {
    for (written, mark) in [
        ("- [ ] ", "☐ "),
        ("- [x] ", "☑ "),
        ("- ", "• "),
        ("* ", "• "),
        ("+ ", "• "),
    ] {
        if let Some(rest) = text.strip_prefix(written) {
            return (mark.to_owned(), rest, theme.text);
        }
    }
    if let Some(rest) = text.strip_prefix('>') {
        return ("│ ".to_owned(), rest.trim_start(), theme.muted);
    }
    let digits = text.bytes().take_while(u8::is_ascii_digit).count();
    if (1..=3).contains(&digits) && text[digits..].starts_with(". ") {
        return (
            text[..digits + 2].to_owned(),
            &text[digits + 2..],
            theme.text,
        );
    }
    (String::new(), text, theme.text)
}

/// The marks inside a line: `code`, **strong**, *slanted* and links.
fn inline(text: &str, base: Style, theme: &Theme) -> Vec<Span> {
    let mut spans = Vec::new();
    let mut plain = String::new();
    let mut rest = text;
    while let Some(c) = rest.chars().next() {
        if let Some((found, after)) = marked(rest, plain.chars().last(), base, theme) {
            if !plain.is_empty() {
                spans.push(span(std::mem::take(&mut plain), base));
            }
            spans.push(found);
            rest = after;
        } else {
            plain.push(c);
            rest = &rest[c.len_utf8()..];
        }
    }
    if !plain.is_empty() {
        spans.push(span(plain, base));
    }
    spans
}

/// The marked text `rest` begins with, and what follows it.
fn marked<'a>(
    rest: &'a str,
    before: Option<char>,
    base: Style,
    theme: &Theme,
) -> Option<(Span, &'a str)> {
    if let Some(inner) = rest.strip_prefix('`') {
        let end = inner.find('`').filter(|e| *e > 0)?;
        return Some((span(&inner[..end], theme.code), &inner[end + 1..]));
    }
    if rest.starts_with('[') {
        let end = rest.find("](")?;
        let close = end + rest[end..].find(')')?;
        let link = span(&rest[1..end], theme.accent.underline(true));
        return Some((link, &rest[close + 1..]));
    }
    // snake_case and 2*3 are no marks.
    if before.is_some_and(char::is_alphanumeric) {
        return None;
    }
    let (mark, inner) = ["**", "__", "*", "_"]
        .into_iter()
        .find_map(|mark| Some((mark, rest.strip_prefix(mark)?)))?;
    let style = if mark.len() == 2 {
        base.bold(true)
    } else {
        base.italic(true)
    };
    weighted(inner, mark).map(|end| (span(&inner[..end], style), &inner[end + mark.len()..]))
}

/// Where the text ends that `inner` begins with and `mark` closes.
fn weighted(inner: &str, mark: &str) -> Option<usize> {
    let end = inner.find(mark).filter(|e| *e > 0)?;
    let is_loose = inner.starts_with(' ') || inner[..end].ends_with(' ');
    (!is_loose).then_some(end)
}

fn is_row(line: &str) -> bool {
    line.starts_with('|') && line.trim_end().len() > 1
}

fn is_rule_row(line: &str) -> bool {
    let line = line.trim();
    is_row(line) && line.contains('-') && line.bytes().all(|b| b"|-: ".contains(&b))
}

fn cells(row: &str) -> Vec<String> {
    let row = row.trim().trim_start_matches('|');
    let row = row.strip_suffix('|').unwrap_or(row);
    row.split('|').map(|c| c.trim().to_owned()).collect()
}

/// `widths`, of which the widest give way until all have room.
fn fitted(mut widths: Vec<usize>, room: usize) -> Vec<usize> {
    while widths.iter().sum::<usize>() > room {
        let Some(widest) = widths.iter_mut().max().filter(|w| **w > 1) else {
            break;
        };
        *widest -= 1;
    }
    widths
}

/// A table: its head, and a line below each row. A cell that has no room is
/// cut, so that the columns stay in line.
fn table(rows: &[Vec<String>], columns: usize, theme: &Theme, out: &mut Vec<String>) {
    let count = rows.iter().map(Vec::len).max().unwrap_or(1);
    let paint = |cell: &str, style| -> String {
        inline(cell, style, theme)
            .iter()
            .map(|s| s.style.paint(&s.text))
            .collect()
    };
    let wide = |at: usize| {
        let cells = rows.iter().filter_map(|r| r.get(at));
        let widths = cells.map(|c| width(&paint(c, theme.text)));
        widths.max().unwrap_or(0)
    };
    let gaps = 3 * (count - 1);
    let widths = fitted((0..count).map(wide).collect(), columns.saturating_sub(gaps));
    for (i, row) in rows.iter().enumerate() {
        let style = if i == 0 { theme.strong } else { theme.text };
        let cell = |(at, w): (usize, &usize)| {
            let text = row.get(at).map(|c| paint(c, style)).unwrap_or_default();
            fill(&cut(&text, *w), *w, theme.text)
        };
        let line: Vec<String> = widths.iter().enumerate().map(cell).collect();
        out.push(cut(line.join("   ").trim_end(), columns));
        if i == 0 {
            let rule = (widths.iter().sum::<usize>() + gaps).min(columns);
            out.push(theme.rule.paint(&"─".repeat(rule)));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use petitcarnets::style::strip_ansi;

    fn plain(text: &str, columns: usize) -> Vec<String> {
        lines(text, columns, &Theme::plain())
            .iter()
            .map(|l| strip_ansi(l).trim_end().to_owned())
            .collect()
    }

    #[test]
    fn lists_quotes_and_headings_take_their_shape() {
        let text = "## A *title*\n\n- **Queue first.** one two three\n  - in\n1. x\n- [ ] do\n- [x] did\n> said\n---";
        let shown = [
            "A title",
            "",
            "• Queue first. one",
            "  two three",
            "  • in",
            "1. x",
            "☐ do",
            "☑ did",
            "│ said",
            "──────────────────",
        ];
        assert_eq!(plain(text, 18), shown);
    }

    #[test]
    fn marks_inside_a_line_are_styled_and_taken_away() {
        let line = &lines("a `b` **c** [d](http://e) *f*", 80, &Theme::new(true, ""))[0];
        assert_eq!(strip_ansi(line), "a b c d f");
        assert!(line.contains("\u{1b}[1mc") && line.contains("\u{1b}[3mf"));
    }

    #[test]
    fn what_only_looks_like_a_mark_is_shown_as_written() {
        for text in [
            "snake_case_name",
            "2 * 3 * 4",
            "2*3*4",
            "**open",
            "`",
            "[a] (b)",
            "#tag",
            "a**",
            "a ****",
            "a `` b",
            "x ** a** y",
            "x **a ** y",
            "|\n|-|",
            "| a |\n| b |",
            "| a |\n| b-c |",
            "| a |\n-----x",
        ] {
            assert_eq!(plain(text, 80), text.lines().collect::<Vec<_>>());
        }
    }

    #[test]
    fn code_is_shown_as_written_also_without_its_end() {
        let shown = ["x", "  **a**", "    - b", "y"];
        assert_eq!(plain("x\n```rust\n**a**\n  - b\n```\ny", 80), shown);
        assert_eq!(plain("```\nstill coming", 80), ["  still coming"]);
    }

    #[test]
    fn a_table_keeps_its_columns_in_line() {
        let text = "| Check | Result |\n|---|:-:|\n| **Unit** tests | 14 passed |\n| Size | +1 |";
        let shown = [
            "Check        Result",
            "──────────────────────",
            "Unit tests   14 passed",
            "Size         +1",
        ];
        assert_eq!(plain(text, 80), shown);
        assert_eq!(plain("| a | b", 80), ["| a | b"], "a row alone is no table");
    }

    #[test]
    fn no_line_of_markdown_is_wider_than_asked() {
        let text = "# Title of some length\n- item `with code` and **strong words** here\n> quote quote quote\n| a long head | another long head | x |\n|--|--|--|\n| cell cell cell | 日本語日本語 | y |\n```\na very long line of code that goes on\n```\n12. numbered item\n----";
        for columns in 8..60 {
            for line in lines(text, columns, &Theme::new(true, "")) {
                assert!(
                    width(&line) <= columns,
                    "{columns}: {:?}",
                    strip_ansi(&line)
                );
            }
        }
    }

    #[test]
    fn only_a_number_with_a_dot_begins_an_item() {
        for (text, shown) in [
            ("12 apples and pears", ["12 apples", "and pears"]),
            ("12. apples pears", ["12. apples", "    pears"]),
            ("2026. A good year", ["2026. A", "good year"]),
        ] {
            assert_eq!(plain(text, 10), shown);
        }
        assert_eq!(plain("1", 10), ["1"]);
        let deep = format!("{}- x", " ".repeat(40));
        assert_eq!(plain(&deep, 30), [format!("{}\u{2022} x", " ".repeat(10))]);
    }

    #[test]
    fn the_widest_columns_give_way_until_all_have_room() {
        for (widths, room, fit) in [
            (vec![3, 3], 6, vec![3, 3]),
            (vec![5, 2], 6, vec![4, 2]),
            (vec![9, 2, 4], 7, vec![3, 2, 2]),
            (vec![3, 1], 1, vec![1, 1]),
        ] {
            assert_eq!(fitted(widths, room), fit);
        }
        let table = plain("| a | b | c | d |\n|-|-|-|-|", 80);
        assert_eq!(table, ["a   b   c   d", &"\u{2500}".repeat(13)]);
        assert_eq!(plain("| a |\n|-|", 80), ["a", "\u{2500}"]);
    }
}
