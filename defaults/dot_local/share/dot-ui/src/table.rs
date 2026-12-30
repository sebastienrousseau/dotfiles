// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A table with a border around it.

use crate::palette::Styles;
use crate::text::{cleaned, lines, width, without_tabs};
use petitcarnets::style::Style;
use std::io::{self, Read, Write};

/// What separates two cells of a line: U+001F, the unit separator.
const SEPARATOR: char = '\u{1F}';

/// Reads rows from `input`, the first of them the headers, and writes them as
/// a table, indented by two spaces as the rest of what `dot` prints. No input
/// is no table.
///
/// # Errors
///
/// When `output` cannot be written to.
///
/// ```
/// use dot_ui::{palette::{Background, Palette, Styles}, table, terminal::Profile};
///
/// let palette = Palette::load(&Default::default(), Background::Dark);
/// let styles = Styles::new(&palette, Profile::Plain);
/// let mut drawn = Vec::new();
/// table::draw(&styles, "Name\x1fUse\nll\x1flist".as_bytes(), &mut drawn)?;
/// assert_eq!(String::from_utf8_lossy(&drawn), "  ╭──────┬──────╮
///   │ Name │ Use  │
///   ├──────┼──────┤
///   │ ll   │ list │
///   ╰──────┴──────╯
/// ");
/// # Ok::<(), std::io::Error>(())
/// ```
pub fn draw(styles: &Styles, input: impl Read, output: &mut dyn Write) -> io::Result<()> {
    let mut rows: Vec<Vec<String>> = lines(input).map(|line| cells(&line)).collect();
    let columns = rows.iter().map(Vec::len).max().unwrap_or_default();
    for row in &mut rows {
        row.resize(columns, String::new());
    }
    let widths: Vec<usize> = (0..columns)
        .map(|i| {
            rows.iter()
                .map(|row| width(&row[i]))
                .max()
                .unwrap_or_default()
        })
        .collect();
    let Some((headers, rows)) = rows.split_first() else {
        return Ok(());
    };
    let edge = styles.border;
    let mut table = rule(edge, ["╭", "┬", "╮"], &widths);
    table += &line(edge, styles.strong, headers, &widths);
    table += &rule(edge, ["├", "┼", "┤"], &widths);
    for row in rows {
        table += &line(edge, Style::new(), row, &widths);
    }
    table += &rule(edge, ["╰", "┴", "╯"], &widths);
    output.write_all(table.as_bytes())?;
    output.flush()
}

/// The cells of a line. It is split first: the separator is a control
/// character too.
fn cells(line: &str) -> Vec<String> {
    line.split(SEPARATOR)
        .map(|cell| without_tabs(&cleaned(cell)))
        .collect()
}

/// A line across the table: `left`, `─` over each column with `between` them,
/// and `right`.
fn rule(edge: Style, [left, between, right]: [&str; 3], widths: &[usize]) -> String {
    let dashes: Vec<String> = widths
        .iter()
        .map(|width| edge.paint(&"─".repeat(width + 2)))
        .collect();
    let dashes = dashes.join(&edge.paint(between));
    format!("  {}{dashes}{}\n", edge.paint(left), edge.paint(right))
}

/// The cells of one row, each with a space on both sides.
fn line(edge: Style, style: Style, cells: &[String], widths: &[usize]) -> String {
    let edge = edge.paint("│");
    let cells: Vec<String> = cells
        .iter()
        .zip(widths)
        .map(|(cell, columns)| {
            let room = " ".repeat(columns - width(cell));
            format!(" {}{room} ", style.paint(cell))
        })
        .collect();
    format!("  {edge}{}{edge}\n", cells.join(&edge))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn drawn(input: &str) -> String {
        let mut output = Vec::new();
        draw(&Styles::default(), input.as_bytes(), &mut output).unwrap();
        String::from_utf8(output).unwrap()
    }

    #[test]
    fn no_rows_draw_no_table() {
        assert_eq!(drawn(""), "");
    }

    #[test]
    fn headers_alone_are_a_table() {
        assert_eq!(
            drawn("A\x1fBee\n"),
            "  ╭───┬─────╮\n  │ A │ Bee │\n  ├───┼─────┤\n  ╰───┴─────╯\n"
        );
    }

    #[test]
    fn short_rows_are_filled_with_blank_cells() {
        assert_eq!(
            drawn("A\n1\x1f2\x1f日本\n3"),
            "  ╭───┬───┬──────╮\n  │ A │   │      │\n  ├───┼───┼──────┤\n  \
             │ 1 │ 2 │ 日本 │\n  │ 3 │   │      │\n  ╰───┴───┴──────╯\n"
        );
    }

    #[test]
    fn cells_hold_no_control_characters() {
        let table = drawn("A\na\tb\x1b]52;c;x\x07");
        assert!(
            table.contains("│ a    b\u{FFFD}]52;c;x\u{FFFD} │"),
            "{table}"
        );
    }
}
