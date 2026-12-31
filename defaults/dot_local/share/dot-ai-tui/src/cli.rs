// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the program was asked to do, from its first word.

use crate::environment::Environment;
use crate::stay::Ask;
use crate::{beonux, cost, runlog, watch};
use std::io::Write;

/// What is left to do after the words were read.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Next {
    /// Nothing: a command ran, and ended well.
    Done,
    /// There was no word but what to show: open the screen.
    OpenScreen(Ask),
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

/// What the program understands. People start it as `dot ai`.
const USAGE: &str = "\
Usage: dot-ai-tui [OPTIONS] [COMMAND]

The screen of `dot ai`. Without a command it opens, or goes back to the one
that is open.

Commands:
  cost             Print what agent sessions cost, as `dot ai cost show`
  watch            Follow the agents' states, as `dot ai status --watch`

Options:
  -c, --continue   Open it at the latest thread of this folder
  -r, --resume     Open it at the list of all threads
  -h, --help       Show this help and exit
      --version    Print the version and exit
";

/// Runs the command the first of `arguments` names. Without a word there is
/// the screen; a word that is not known opens nothing.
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
        return Ok(Next::OpenScreen(Ask::Here));
    };
    let ask = match command.as_str() {
        "-c" | "--continue" => Some(Ask::Latest),
        "-r" | "--resume" => Some(Ask::List),
        _ => None,
    };
    if let Some(ask) = ask.filter(|_| rest.is_empty()) {
        return Ok(Next::OpenScreen(ask));
    }
    match command.as_str() {
        "--version" => {
            let line = writeln!(out, "dot-ai-tui {}", version());
            line.map_err(|e| crate::environment::reason(&e))
        }
        "--help" | "-h" => {
            let text = out.write_all(USAGE.as_bytes());
            text.map_err(|e| crate::environment::reason(&e))
        }
        "--log-event" => runlog::log_event(rest, environment),
        "watch" => watch::run(environment, out),
        beonux::NAME => {
            let socket = beonux::socket(environment);
            let talk = beonux::talk(&socket, std::io::stdin().lock(), std::io::stdout);
            talk.map_err(|e| crate::environment::reason(&e))
        }
        "cost" => cost::run(rest, environment, out),
        _ => Err(format!("unknown command {command:?}\n{USAGE}")),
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
        for word in ["--version", "--help"] {
            assert!(run(&[word.to_owned()], &environment, &mut no_room).is_err());
        }
    }

    #[test]
    fn the_first_word_names_the_command() {
        let release = named(option_env!("DOT_VERSION"));
        let (next, text) = answer(&["--version"]);
        assert_eq!(
            (next, text),
            (Ok(Next::Done), format!("dot-ai-tui {release}\n"))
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
    fn only_no_word_at_all_opens_the_screen() {
        for (words, ask) in [
            (vec![], Ask::Here),
            (vec!["-c"], Ask::Latest),
            (vec!["--continue"], Ask::Latest),
            (vec!["-r"], Ask::List),
            (vec!["--resume"], Ask::List),
        ] {
            assert_eq!(answer(&words), (Ok(Next::OpenScreen(ask)), String::new()));
        }
        for help in ["--help", "-h"] {
            assert_eq!(answer(&[help]), (Ok(Next::Done), USAGE.to_owned()));
        }
        for words in [
            vec!["frob"],
            vec!["costs"],
            vec!["", "cost"],
            vec!["-c", "x"],
        ] {
            let (next, text) = answer(&words);
            let why = next.unwrap_err();
            assert!(why.starts_with(&format!("unknown command {:?}\nUsage: ", words[0])));
            assert_eq!(text, "", "nothing on the output");
        }
    }
}
