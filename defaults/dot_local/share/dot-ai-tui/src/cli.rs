// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the program was asked to do, from its first word.

use crate::environment::Environment;
use crate::{cost, runlog, watch};
use std::io::Write;

/// What is left to do after the words were read.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Next {
    /// Nothing: a command ran, and ended well.
    Done,
    /// The words name no command: open the screen.
    OpenScreen,
}

/// The release, which the build puts into `DOT_VERSION`.
#[must_use]
pub fn version() -> &'static str {
    named(option_env!("DOT_VERSION"))
}

/// The release that the build was told, or `dev` when it was told none.
fn named(told: Option<&'static str>) -> &'static str {
    match told {
        None | Some("") => "dev",
        Some(version) => version,
    }
}

/// Runs the command the first of `arguments` names; any other word opens the
/// screen, as it always did.
///
/// # Errors
///
/// What to tell the user, after `dot-ai-tui: `, with status 1.
pub fn run(
    arguments: &[String],
    environment: &Environment,
    out: &mut dyn Write,
) -> Result<Next, String> {
    let Some((command, rest)) = arguments.split_first() else {
        return Ok(Next::OpenScreen);
    };
    match command.as_str() {
        "--version" => {
            let line = writeln!(out, "dot-ai-tui {}", version());
            line.map_err(|e| crate::environment::reason(&e))
        }
        "--log-event" => runlog::log_event(rest, environment),
        "watch" => watch::run(environment, out),
        "cost" => cost::run(rest, environment, out),
        _ => return Ok(Next::OpenScreen),
    }
    .map(|()| Next::Done)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::UNIX_EPOCH;

    /// The answer to `words`, and what was printed.
    fn answer(words: &[&str]) -> (Result<Next, String>, String) {
        let words: Vec<String> = words.iter().map(|w| (*w).to_owned()).collect();
        let environment = Environment::fixed(&[("HOME", "/nonexistent")], "box", UNIX_EPOCH);
        let mut out = Vec::new();
        let answer = run(&words, &environment, &mut out);
        (answer, String::from_utf8(out).unwrap())
    }

    #[test]
    fn a_build_that_is_told_no_release_is_a_dev_one() {
        let told = [None, Some(""), Some("0.2.581")];
        assert_eq!(told.map(named), ["dev", "dev", "0.2.581"]);
    }

    #[test]
    fn a_version_that_cannot_be_written_is_an_error() {
        let environment = Environment::fixed(&[], "box", UNIX_EPOCH);
        let mut no_room: &mut [u8] = &mut [];
        let answer = run(&["--version".to_owned()], &environment, &mut no_room);
        assert!(answer.is_err());
    }

    #[test]
    fn the_first_word_names_the_command() {
        let (next, text) = answer(&["--version"]);
        assert_eq!(
            (next, text),
            (Ok(Next::Done), format!("dot-ai-tui {}\n", version()))
        );
        let (next, text) = answer(&["cost"]);
        assert_eq!(
            (next, text.as_str()),
            (Ok(Next::Done), "No agent usage in the last 30 days.\n")
        );
        assert!(
            answer(&["cost", "--by", "x"])
                .0
                .unwrap_err()
                .starts_with("usage: dot ai cost show")
        );
        assert!(
            answer(&["--log-event", "x"])
                .0
                .unwrap_err()
                .starts_with("usage: --log-event")
        );
        assert!(answer(&["watch"]).0.unwrap_err().contains("runtime dir"));
    }

    #[test]
    fn any_other_word_opens_the_screen() {
        for words in [
            vec![],
            vec!["frob"],
            vec!["--help"],
            vec!["costs"],
            vec!["", "cost"],
        ] {
            assert_eq!(answer(&words), (Ok(Next::OpenScreen), String::new()));
        }
    }
}
