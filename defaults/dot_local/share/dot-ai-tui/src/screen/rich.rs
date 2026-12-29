// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Styled text laid out in lines, each of which stands on its own: beside
//! another column, no style may run over the end of a line.

use petitcarnets::style::{Style, strip_ansi, truncate_with, width};

/// A run of text in one style.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Span {
    /// The text.
    pub text: String,
    /// Its style.
    pub style: Style,
}

/// A run of text in a style.
#[must_use]
pub fn span(text: impl Into<String>, style: Style) -> Span {
    Span {
        text: text.into(),
        style,
    }
}

/// Whether `c` is a mark that reorders text, so that it reads as what it is not.
#[must_use]
pub const fn turns(c: char) -> bool {
    matches!(
        c,
        '\u{200E}' | '\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}'
    )
}

/// `text` as it may be shown: what an agent, a file name or a tool's output
/// says must not move the cursor, change the title or hide other text.
#[must_use]
pub fn shown(text: &str) -> String {
    let plain = strip_ansi(text);
    let mut out = String::with_capacity(plain.len());
    for c in plain.chars() {
        match c {
            '\n' => out.push(c),
            '\t' => out.push_str("    "),
            c if c.is_control() || turns(c) => {}
            c => out.push(c),
        }
    }
    out
}

/// `text` as it may be shown where one line is all it gets.
#[must_use]
pub fn shown_in_line(text: &str) -> String {
    shown(text).replace('\n', " ")
}

/// `text` cut to `columns`, with a mark where it was cut.
#[must_use]
pub fn cut(text: &str, columns: usize) -> String {
    truncate_with(text, columns, "…")
}

/// `line`, painted already, filled up to `columns` in `style`.
#[must_use]
pub fn fill(line: &str, columns: usize, style: Style) -> String {
    let room = columns.saturating_sub(width(line));
    format!("{line}{}", style.paint(&" ".repeat(room)))
}

/// `left` and `right` at the two ends of `columns`, on `ground`; `left` gives
/// way.
#[must_use]
pub fn ends(left: &str, right: &str, columns: usize, ground: Style) -> String {
    let taken = if right.is_empty() {
        0
    } else {
        width(right) + 1
    };
    let left = truncate_with(left, columns.saturating_sub(taken), &ground.paint("…"));
    let gap = columns.saturating_sub(width(&left) + width(right));
    cut(
        &format!("{left}{}{right}", ground.paint(&" ".repeat(gap))),
        columns,
    )
}

/// The spans in lines of at most `columns`, broken between words; a word that
/// is longer than a line is broken inside.
#[must_use]
pub fn flow(spans: &[Span], columns: usize) -> Vec<String> {
    let columns = columns.max(1);
    let mut lines = Lines {
        done: Vec::new(),
        line: String::new(),
        at: 0,
        columns,
    };
    let mut word: Vec<Span> = Vec::new();
    for span in spans {
        let mut rest = span.text.as_str();
        while let Some(at) = rest.find([' ', '\n']) {
            word.push(Span {
                text: rest[..at].to_owned(),
                style: span.style,
            });
            lines.word(&std::mem::take(&mut word));
            if rest.as_bytes()[at] == b'\n' {
                lines.end();
            } else {
                lines.blank(span.style);
            }
            rest = &rest[at + 1..];
        }
        word.push(Span {
            text: rest.to_owned(),
            style: span.style,
        });
    }
    lines.word(&word);
    lines.end();
    lines.done
}

struct Lines {
    done: Vec<String>,
    line: String,
    at: usize,
    columns: usize,
}

impl Lines {
    fn end(&mut self) {
        self.done.push(
            std::mem::take(&mut self.line)
                .trim_end_matches(' ')
                .to_owned(),
        );
        self.at = 0;
    }

    fn blank(&mut self, style: Style) {
        // At the end of a line a blank is where it was broken.
        if self.at < self.columns {
            self.line.push_str(&style.paint(" "));
            self.at += 1;
        }
    }

    fn word(&mut self, parts: &[Span]) {
        let wide: usize = parts.iter().map(|p| width(&p.text)).sum();
        if self.at > 0 && self.at + wide > self.columns {
            self.end();
        }
        for part in parts {
            self.part(part);
        }
    }

    fn part(&mut self, part: &Span) {
        let mut piece = String::new();
        for c in part.text.chars() {
            let wide = width(c.encode_utf8(&mut [0; 4]));
            if self.at + wide > self.columns && self.at > 0 {
                self.put(&mut piece, part.style);
                self.end();
            }
            piece.push(c);
            self.at += wide;
        }
        self.put(&mut piece, part.style);
    }

    fn put(&mut self, piece: &mut String, style: Style) {
        if !piece.is_empty() {
            self.line.push_str(&style.paint(piece));
            piece.clear();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plain(text: &str, columns: usize) -> Vec<String> {
        flow(&[span(text, Style::new())], columns)
    }

    #[test]
    fn a_letter_wider_than_the_line_has_a_line_of_its_own() {
        assert_eq!(plain("日本", 1), ["日", "本"]);
    }

    #[test]
    fn text_is_broken_between_words() {
        assert_eq!(plain("one two three", 7), ["one two", "three"]);
        assert_eq!(plain("one\n\ntwo", 7), ["one", "", "two"]);
        assert_eq!(plain("", 7), [""]);
        assert_eq!(plain("  in", 7), ["  in"]);
    }

    #[test]
    fn a_word_longer_than_the_line_is_broken_inside() {
        assert_eq!(plain("a abcdefgh", 3), ["a", "abc", "def", "gh"]);
        assert_eq!(plain("日本語", 4), ["日本", "語"]);
        assert_eq!(plain("abc", 0), ["a", "b", "c"]);
    }

    #[test]
    fn a_style_ends_with_its_line_and_begins_again_on_the_next() {
        let bold = Style::new().bold(true);
        let lines = flow(&[span("a", Style::new()), span("b cc dd", bold)], 5);
        assert_eq!(lines.len(), 2);
        for line in &lines {
            assert!(
                line.ends_with("\u{1b}[0m") && line.contains("\u{1b}[1m"),
                "{line:?}"
            );
        }
        assert_eq!(strip_ansi(&lines[0]), "ab cc");
    }

    #[test]
    fn no_line_is_wider_than_asked() {
        let text = "Ünïcödé 日本語 text, with-some-very-long-words and\nlines 👩‍👩‍👧 x";
        for columns in 2..40 {
            for line in plain(text, columns) {
                assert!(width(&line) <= columns, "{columns}: {line:?}");
            }
        }
    }

    #[test]
    fn what_an_agent_writes_cannot_steer_the_terminal() {
        assert_eq!(
            shown("a\u{1b}[31mb\u{1b}]0;title\u{7}c\r\n\td\u{202E}e"),
            "abc\n    de"
        );
        assert!(!shown("\u{1b}\u{9b}2J\u{0}").chars().any(char::is_control));
    }

    #[test]
    fn two_ends_fill_the_line_and_the_left_gives_way() {
        assert_eq!(ends("left", "r", 8, Style::new()), "left   r");
        assert_eq!(
            strip_ansi(&ends("a long left", "24m", 10, Style::new())),
            "a lon… 24m"
        );
        assert_eq!(fill("ab", 4, Style::new()), "ab  ");
        assert_eq!(fill("abcd", 2, Style::new()), "abcd");
    }
}
