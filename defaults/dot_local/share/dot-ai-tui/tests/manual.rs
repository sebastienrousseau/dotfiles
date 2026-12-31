// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The manual page, which is written by hand because `dot-ai-tui` reads its own
//! arguments: what it names is what `--help` names, and the other way round.

use std::collections::BTreeSet;
use std::process::Command;

/// What stands below a heading of the page, or of the help.
fn below<'a>(text: &'a str, heading: &str, next: &str) -> &'a str {
    let after = text.split_once(heading).map(|(_, after)| after);
    let after = after.unwrap_or_else(|| panic!("no {heading:?}"));
    after.split_once(next).map_or(after, |(part, _)| part)
}

/// The options that `text` names.
fn options(text: &str) -> BTreeSet<&str> {
    let around = |c: char| !c.is_ascii_alphanumeric() && c != '-';
    text.split_whitespace()
        .map(|word| word.trim_matches(around))
        .filter(|word| word.starts_with('-'))
        .collect()
}

/// The first line of each entry in a part of the page.
fn heads(page: &str, section: &str) -> String {
    let part = below(page, &format!("\n.SH {section}\n"), "\n.SH ");
    let entries = part.split(".TP\n").skip(1);
    entries
        .map(|entry| entry.split('\n').next().unwrap_or(""))
        .collect::<Vec<_>>()
        .join("\n")
}

#[test]
fn the_manual_page_names_what_help_names() {
    let told = Command::new(env!("CARGO_BIN_EXE_dot-ai-tui"))
        .arg("--help")
        .output()
        .expect("it runs");
    let help = String::from_utf8(told.stdout).expect("it is text");
    let page = include_str!("../man/dot-ai-tui.1").replace("\\-", "-");

    let offered = below(&help, "Commands:\n", "\n\n").lines();
    let offered: BTreeSet<_> = offered
        .filter_map(|l| l.split_whitespace().next())
        .collect();
    let described = heads(&page, "COMMANDS").replace(".B ", "");
    assert_eq!(offered, described.lines().collect());

    let offered = below(&help, "Options:\n", "\n\n").lines();
    let offered: Vec<_> = offered.map(|l| l.get(..18).unwrap_or(l)).collect();
    let described = heads(&page, "OPTIONS");
    assert_eq!(options(&offered.join("\n")), options(&described));

    for section in [
        "NAME",
        "SYNOPSIS",
        "DESCRIPTION",
        "EXIT STATUS",
        "ENVIRONMENT",
        "EXAMPLES",
        "REPORTING BUGS",
        "SEE ALSO",
    ] {
        let part = below(&page, &format!("\n.SH {section}\n"), "\n.SH ");
        assert!(!part.is_empty(), "{section}");
    }
}
