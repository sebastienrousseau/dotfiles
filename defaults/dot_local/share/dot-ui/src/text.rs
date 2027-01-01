// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Text from other programs: read a line at a time, made harmless, measured.
//!
//! Every string on the screen comes from another process, so a crafted value
//! could hold escape sequences (a clipboard write, a cleared screen) or
//! characters that turn the direction of the text so that it reads as
//! something else (CWE-150, CWE-451). [`cleaned`] makes both visible.

use petitcarnets::style::{Style, WidthMethod};
use std::io::{BufRead as _, BufReader, Read};

/// A longer line ends the input: nothing `dot` sends comes near it.
const LONGEST_LINE: u64 = 1024 * 1024;

/// `text` with every control character but tab and newline, and those that
/// embed, override or isolate a direction, as U+FFFD.
///
/// ```
/// assert_eq!(dot_ui::text::cleaned("a\x1b[2J\u{202E}b"), "a\u{FFFD}[2J\u{FFFD}b");
/// ```
#[must_use]
pub fn cleaned(text: &str) -> String {
    let is_harmful = |c: char| {
        (c.is_control() && c != '\t' && c != '\n')
            || matches!(c, '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}')
    };
    text.replace(is_harmful, "\u{FFFD}")
}

/// `bytes` as text, each byte that is no part of a character as U+FFFD.
#[must_use]
pub fn decoded(bytes: &[u8]) -> String {
    bytes
        .utf8_chunks()
        .flat_map(|chunk| {
            let lost = "\u{FFFD}".repeat(chunk.invalid().len());
            [chunk.valid().to_owned(), lost]
        })
        .collect()
}

/// `text` with four spaces for each tab, whose width a terminal decides.
#[must_use]
pub fn without_tabs(text: &str) -> String {
    text.replace('\t', "    ")
}

/// The cells `text` takes on a terminal.
///
/// ```
/// assert_eq!(dot_ui::text::width("日本"), 4);
/// ```
#[must_use]
pub fn width(text: &str) -> usize {
    WidthMethod::GraphemeWidth.string_width(text)
}

/// `text` followed by the spaces that make it `columns` wide.
///
/// A mark that joins what follows it, such as U+070F, takes the first space
/// into its own cell: then it is one more.
///
/// ```
/// use dot_ui::text::{padded, width};
///
/// assert_eq!(width(&padded("a\u{070F}", 4)), 4);
/// ```
#[must_use]
pub fn padded(text: &str, columns: usize) -> String {
    let mut cell = format!("{text}{}", " ".repeat(columns.saturating_sub(width(text))));
    if width(&cell) < columns {
        cell.push(' ');
    }
    cell
}

/// Each line of `text` in `style`, without tabs.
#[must_use]
pub fn painted(style: Style, text: &str) -> String {
    let lines: Vec<String> = without_tabs(text)
        .split('\n')
        .map(|line| style.paint(line))
        .collect();
    lines.join("\n")
}

/// The lines of `input` without their ends, each as soon as it is there.
pub fn lines(input: impl Read) -> impl Iterator<Item = String> {
    let mut input = BufReader::new(input);
    std::iter::from_fn(move || {
        let mut line = Vec::new();
        let read = input
            .by_ref()
            .take(LONGEST_LINE)
            .read_until(b'\n', &mut line)
            .ok()?;
        let is_whole = line.last() == Some(&b'\n');
        if is_whole {
            line.pop();
        }
        if read == 0 || (!is_whole && line.len() as u64 == LONGEST_LINE) {
            return None;
        }
        if line.last() == Some(&b'\r') {
            line.pop();
        }
        Some(decoded(&line))
    })
    .fuse()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_cell_is_full_after_a_mark_that_joins_a_space() {
        for (text, cell) in [
            ("a\u{070F}", "a\u{070F}    "),
            ("ab", "ab  "),
            ("abcde", "abcde"),
        ] {
            assert_eq!(padded(text, 4), cell);
        }
        assert_eq!(width(&padded("a\u{070F}", 4)), 4);
    }

    #[test]
    fn a_line_of_100000_letters_is_read_whole() {
        let text = "x".repeat(100_000) + "\nb";
        let read: Vec<usize> = lines(text.as_bytes()).map(|line| line.len()).collect();
        assert_eq!(read, [100_000, 1]);
    }

    #[test]
    fn control_and_direction_characters_become_visible() {
        for (from, to) in [
            ("plain text", "plain text"),
            ("tab\tand\nnewline", "tab\tand\nnewline"),
            ("\x1b[2J", "\u{FFFD}[2J"),
            ("\0\x7f\u{85}\u{9b}", "\u{FFFD}\u{FFFD}\u{FFFD}\u{FFFD}"),
            ("a\u{202A}b\u{202E}c", "a\u{FFFD}b\u{FFFD}c"),
            (
                "\u{2066}\u{2067}\u{2068}\u{2069}",
                "\u{FFFD}\u{FFFD}\u{FFFD}\u{FFFD}",
            ),
            // The neighbours of those ranges are ordinary text.
            (
                "\u{2029}\u{202F}\u{2065}\u{206A}",
                "\u{2029}\u{202F}\u{2065}\u{206A}",
            ),
            ("héllo ✓ 日本", "héllo ✓ 日本"),
        ] {
            assert_eq!(cleaned(from), to, "{from:?}");
        }
    }

    #[test]
    fn every_byte_of_no_character_is_replaced() {
        assert_eq!(decoded(b"a\xe2\x82b\xff"), "a\u{FFFD}\u{FFFD}b\u{FFFD}");
        assert_eq!(decoded("é".as_bytes()), "é");
    }

    #[test]
    fn lines_come_without_their_ends() {
        let read = |s: &str| lines(s.as_bytes()).collect::<Vec<_>>();
        assert_eq!(read("a\r\n\nb\r\r\nc"), ["a", "", "b\r", "c"]);
        assert_eq!(read(""), [""; 0]);
        assert_eq!(read("\n"), [""]);
    }

    #[test]
    fn a_line_beyond_the_limit_ends_the_input() {
        let limit = usize::try_from(LONGEST_LINE).unwrap();
        let long = "x".repeat(limit);
        assert_eq!(lines(format!("a\n{long}\nb\n").as_bytes()).count(), 1);
        let fits = "x".repeat(limit - 1);
        assert_eq!(lines(format!("a\n{fits}\nb\n").as_bytes()).count(), 3);
    }

    #[test]
    fn each_line_of_a_text_is_painted_alone() {
        let bold = Style::new().bold(true);
        assert_eq!(
            painted(bold, "a\tb\nc"),
            "\x1b[1ma    b\x1b[0m\n\x1b[1mc\x1b[0m"
        );
        assert_eq!(padded("日", 4), "日  ");
        assert_eq!(padded("long", 2), "long");
    }
}
