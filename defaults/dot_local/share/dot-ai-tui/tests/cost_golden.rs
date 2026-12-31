// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! `cost` prints byte for byte what the Go program printed, but for models
//! without a price: `$3.22+` where there is more, `no price` where there is
//! nothing else, and no line for a program that would read 0.
//!
//! `tests/data/cost/golden.txt` holds, after each `$ cost WORDS`, what the Go
//! code answered about the files in `tests/data/cost/home` on 2026-11-09 at
//! noon in London: the report, or after `! ` the error. One line is newer than
//! Go: `unpriced` after `--spend`, the number its `--days 1 --json` gave.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use dot_ai::cost;
use dot_ai::environment::Environment;
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

/// 2026-11-09T12:00:00Z.
const NOW: Duration = Duration::from_secs(1_794_225_600);

const FOLDERS: [(&str, &str); 5] = [
    ("CLAUDE_CONFIG_DIR", "claude"),
    ("CODEX_HOME", "codex"),
    ("XDG_STATE_HOME", "state"),
    ("XDG_DATA_HOME", "data"),
    ("XDG_CACHE_HOME", "cache"),
];

fn testdata() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("tests/data/cost")
}

/// Copies the files below `from`; the one named `0ld` is old, and the one of
/// the till ends within a line, and `empty.jsonl` loses its only byte: a
/// package may hold no empty file.
fn copy_folder(from: &Path, to: &Path) {
    fs::create_dir_all(to).unwrap();
    for entry in fs::read_dir(from).unwrap().flatten() {
        let (from, to) = (entry.path(), to.join(entry.file_name()));
        if from.is_dir() {
            copy_folder(&from, &to);
            continue;
        }
        fs::copy(&from, &to).unwrap();
        let file = File::options().write(true).open(&to).unwrap();
        let name = to.to_str().unwrap();
        if name.ends_with("-till.jsonl") || name.ends_with("empty.jsonl") {
            file.set_len(file.metadata().unwrap().len() - 1).unwrap();
        }
        let days = if name.ends_with("0ld.jsonl") { 100 } else { 0 };
        let written = UNIX_EPOCH + NOW - Duration::from_secs(days * 86_400);
        file.set_modified(written).unwrap();
    }
}

/// A copy of the home, with the run log made from `runs.sql`.
fn home() -> PathBuf {
    let home = std::env::temp_dir().join(format!("dot-ai-golden-{}", std::process::id()));
    let _ = fs::remove_dir_all(&home);
    copy_folder(&testdata().join("home"), &home);
    fs::create_dir(home.join("data")).unwrap();
    let log = home.join("data/dotfiles-ai.db");
    let sql = fs::read_to_string(home.join("runs.sql")).unwrap();
    let mut sqlite = Command::new("sqlite3");
    let made = sqlite
        .args(["-batch", "-init", "/dev/null"])
        .arg(log)
        .arg(sql)
        .status();
    assert!(made.unwrap().success());
    home
}

fn answer(environment: &Environment, words: &str) -> String {
    let words: Vec<String> = words.split_whitespace().map(str::to_owned).collect();
    let mut out = Vec::new();
    let answer = cost::run(&words, environment, &mut out);
    let error = answer.map_or_else(|why| format!("! {why}\n"), |()| String::new());
    String::from_utf8(out).unwrap() + &error
}

#[test]
fn every_report_is_the_one_go_printed() {
    let home = home();
    let folders = FOLDERS.map(|(name, folder)| (name, home.join(folder).display().to_string()));
    let mut variables: Vec<(&str, &str)> = folders.iter().map(|(k, v)| (*k, v.as_str())).collect();
    variables.extend([("PATH", "/usr/bin:/bin"), ("TZ", "Europe/London")]);
    let now: SystemTime = UNIX_EPOCH + NOW;
    let environment = Environment::fixed(&variables, "box", now);
    let golden = fs::read_to_string(testdata().join("golden.txt")).unwrap();
    // Twice: without an index, and with the one the first round left.
    for round in ["fresh", "again"] {
        let mut count = 0;
        for block in golden.strip_prefix("$ cost").unwrap().split("\n$ cost") {
            let (words, want) = block.split_once('\n').unwrap();
            // From 3.50 on, sqlite3 itself writes an escape character as ^[.
            let alike = |text: &str| text.trim_end().replace('\u{FFFD}', "^[");
            let said = answer(&environment, words);
            assert_eq!(alike(&said), alike(want), "{round}:{words}");
            count += 1;
        }
        assert_eq!(count, 89, "every combination");
    }
    fs::remove_dir_all(&home).unwrap();
}
