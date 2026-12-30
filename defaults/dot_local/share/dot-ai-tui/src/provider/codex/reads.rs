// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Codex reads a file unasked, but it does not know one that is spelled with
//! `~`: it asked eight times to read a person's own instructions, a part each
//! time, which it would have read as `/home/…` without a word.

use crate::json::Value;

/// The shells of the system: one of the same name in the project is any
/// program.
const SHELLS: [&str; 3] = ["/sh", "/bash", "/zsh"];
const PLACES: [&str; 4] = ["/bin", "/usr/bin", "/usr/local/bin", "/opt/homebrew/bin"];

/// Whether all that a command does is to read one file under `~/`. Only what
/// is known to the letter counts: an option more, a second command or a sign
/// that a shell acts on, and the person is asked.
pub(super) fn only_reads(params: &Value) -> bool {
    let [action] = params.get("commandActions").items() else {
        return false;
    };
    let inner = action.get("command").as_str();
    // Codex may leave out of its account what it holds to be of no matter.
    let is_all = params.get("command").as_str().split_once(" -lc ");
    let is_all = is_all.is_some_and(|(shell, quoted)| {
        let place = SHELLS.iter().find_map(|name| shell.strip_suffix(name));
        let is_shell = place.is_some_and(|place| PLACES.contains(&place));
        let is_same = ['\'', '"'].map(|q| format!("{q}{inner}{q}") == quoted);
        is_shell && is_same.contains(&true)
    });
    let words: Vec<&str> = inner.split(' ').collect();
    is_all
        && match words[..] {
            ["cat", file] | ["nl", "-ba", file] | ["wc", "-l", file] => is_plain(file),
            ["head" | "tail", "-n", count, file] => is_number(count) && is_plain(file),
            ["sed", "-n", lines, file] => is_range(lines) && is_plain(file),
            _ => false,
        }
}

fn is_plain(file: &str) -> bool {
    let is_usual = |b: u8| b.is_ascii_alphanumeric() || b"._-/".contains(&b);
    let rest = file.strip_prefix("~/");
    rest.is_some_and(|rest| !rest.is_empty() && rest.bytes().all(is_usual))
}

fn is_number(text: &str) -> bool {
    !text.is_empty() && text.bytes().all(|b| b.is_ascii_digit())
}

/// `'1,350p'`: the lines that sed prints.
fn is_range(text: &str) -> bool {
    let inner = text.strip_prefix('\'').and_then(|t| t.strip_suffix("p'"));
    inner.is_some_and(|inner| {
        let (from, to) = inner.split_once(',').unwrap_or((inner, inner));
        is_number(from) && is_number(to)
    })
}
