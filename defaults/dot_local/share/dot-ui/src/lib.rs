// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! dot-ui draws what the `dot` command shows: the steps of a long command,
//! tables, and lists to choose from.
//!
//! The shell does the work (`lib/dot/ui.sh`) and sends rows or events on
//! standard input; this draws them in the colours of the active theme. Where
//! it cannot, it exits with 2 and the shell prints plain text instead.
//!
//! | Command | Reads | Shows |
//! | :--- | :--- | :--- |
//! | `run` | one JSON event a line | the steps, live |
//! | `table` | rows, cells separated by U+001F | a table |
//! | `pick` | one choice a line | a list, on `/dev/tty` |

#![forbid(unsafe_code)]
#![warn(missing_docs)]

pub mod colour;
pub mod decide;
pub mod event;
mod hsluv;
pub mod json;
pub mod live;
pub mod palette;
pub mod pick;
pub mod steps;
pub mod table;
pub mod terminal;
pub mod text;

use palette::{Background, Palette, Styles};
use petitcarnets::Environment;
use std::io::{self, ErrorKind, Read, Write};
use terminal::{Interrupted, Profile};

/// The version `--version` prints: the build sets `DOT_VERSION` to the one in
/// `defaults/.chezmoidata.toml`.
pub const VERSION: &str = match option_env!("DOT_VERSION") {
    Some(version) => version,
    None => "dev",
};

/// The exit status when this cannot run, so that the shell draws instead.
const CANNOT_RUN: u8 = 2;

/// The exit status after Ctrl-C, as a shell reports it.
const INTERRUPTED: u8 = 130;

/// The exit status when nobody reads the output any more, as a shell reports
/// `SIGPIPE`.
const NO_READER: u8 = 141;

/// What a command runs in: the process's streams and environment, or a test's.
pub struct Session<'a> {
    /// The environment variables.
    pub environment: Environment,
    /// Standard input.
    pub input: Box<dyn Read + Send>,
    /// Standard output.
    pub output: &'a mut dyn Write,
    /// Whether standard output is a terminal.
    pub output_is_terminal: bool,
    /// Standard error.
    pub errors: &'a mut dyn Write,
    /// Whether standard error is a terminal.
    pub errors_are_terminal: bool,
}

/// What `--help` prints.
const USAGE: &str = "\
Usage: dot-ui COMMAND [OPTIONS]

What dot draws on a terminal, from lines on standard input.

Commands:
  run              Show steps and their state, live
  table            Print a table from fields with tabs between them
  pick             Let a person choose one of the lines, and print it

Options:
  --header TEXT    pick: the line above the list
  --prompt TEXT    pick: what stands before the search
  -h, --help       Show this help and exit
  -v, --version    Print the version and exit
";

/// Runs the command `arguments` name and returns the exit status.
#[must_use]
pub fn dispatch(arguments: &[String], session: Session<'_>) -> u8 {
    let Some((command, rest)) = arguments.split_first() else {
        complain(session.errors, "missing subcommand (run|pick|table)");
        return CANNOT_RUN;
    };
    match command.as_str() {
        "--version" | "-v" | "version" => {
            let written = writeln!(session.output, "dot-ui {VERSION}");
            status(written, "version", session.errors)
        }
        "--help" | "-h" | "help" => {
            let written = session.output.write_all(USAGE.as_bytes());
            status(written, "help", session.errors)
        }
        "run" => run(session),
        "table" => table(session),
        "pick" => pick(rest, session),
        other => {
            complain(session.errors, &format!("unsupported subcommand: {other}"));
            CANNOT_RUN
        }
    }
}

/// Writes `message` to `errors`. Nothing can be done when that fails too.
fn complain(errors: &mut dyn Write, message: &str) {
    let _ = writeln!(errors, "dot-ui: {message}");
}

/// The exit status for what drawing `command` came to.
fn status(result: io::Result<()>, command: &str, errors: &mut dyn Write) -> u8 {
    match result {
        Ok(()) => 0,
        Err(e) if e.kind() == ErrorKind::BrokenPipe => NO_READER,
        Err(e) => {
            let _ = writeln!(errors, "dot-ui {command}: {e}");
            1
        }
    }
}

/// Whether one still frame was asked for: `DOT_UI_SNAPSHOT=1`.
fn is_snapshot(environment: &Environment) -> bool {
    environment.var("DOT_UI_SNAPSHOT") == "1"
}

/// The styles of the steps. The terminal is asked for its background only when
/// the answer makes a difference.
fn styles(session: &Session<'_>) -> Result<Styles, Interrupted> {
    let environment = &session.environment;
    let profile = Profile::detect(session.output_is_terminal, environment);
    let on = |background| Styles::new(&Palette::load(environment, background), profile);
    let (dark, light) = (on(Background::Dark), on(Background::Light));
    if !session.output_is_terminal || dark == light {
        return Ok(dark);
    }
    Ok(match terminal::background(environment)? {
        Background::Dark => dark,
        Background::Light => light,
    })
}

/// `run`: the steps, live on a terminal, else as they were at the end.
fn run(session: Session<'_>) -> u8 {
    let Ok(styles) = styles(&session) else {
        return INTERRUPTED;
    };
    let drawn = if session.output_is_terminal && !is_snapshot(&session.environment) {
        live::draw(&styles, session.input, session.output)
    } else {
        steps::draw_last_frame(&styles, session.input, session.output)
    };
    status(drawn, "run", session.errors)
}

/// `table`: the rows with a border around them, the one thing with a colour.
/// The terminal is asked nothing: that takes time for each table, and an
/// answer that comes too late is typed into the shell.
fn table(session: Session<'_>) -> u8 {
    let profile = Profile::detect(session.output_is_terminal, &session.environment);
    let styles = Styles::new(&Palette::for_table(&session.environment), profile);
    let drawn = table::draw(&styles, session.input, session.output);
    status(drawn, "table", session.errors)
}

/// `pick`: prints the chosen line and returns 0, or prints nothing and
/// returns 1 when the user chose none, 2 when there is no terminal.
fn pick(arguments: &[String], session: Session<'_>) -> u8 {
    let (header, prompt) = pick::titles(arguments);
    let choices = pick::choices(session.input);
    // Standard error is still a terminal when `$(...)` takes the output. When
    // it is none, nobody is there to answer.
    if is_snapshot(&session.environment) || !session.errors_are_terminal {
        return CANNOT_RUN;
    }
    let picker = pick::Picker::new(header, prompt, choices, session.environment);
    match pick::ask(picker, petitcarnets::Terminal::new()) {
        Some(pick::Outcome::Chosen(line)) => {
            let written = writeln!(session.output, "{line}");
            status(written, "pick", session.errors)
        }
        Some(pick::Outcome::Cancelled) => 1,
        None => CANNOT_RUN,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs::File;
    use std::os::unix::net::UnixStream;

    /// Runs a command with this input and environment, on no terminal, and
    /// returns its status, output and errors.
    fn ran(arguments: &[&str], input: &str, variables: &[(&str, &str)]) -> (u8, String, String) {
        let arguments: Vec<String> = arguments.iter().map(|a| (*a).to_owned()).collect();
        let (mut output, mut errors) = (Vec::new(), Vec::new());
        let status = dispatch(
            &arguments,
            Session {
                environment: variables.iter().copied().collect(),
                input: Box::new(io::Cursor::new(input.to_owned())),
                output: &mut output,
                output_is_terminal: false,
                errors: &mut errors,
                errors_are_terminal: false,
            },
        );
        let text = |bytes| String::from_utf8(bytes).unwrap();
        (status, text(output), text(errors))
    }

    #[test]
    fn the_version_is_printed_for_each_spelling() {
        for argument in ["--version", "-v", "version"] {
            let want = (0, format!("dot-ui {VERSION}\n"), String::new());
            assert_eq!(ran(&[argument], "", &[]), want);
        }
    }

    #[test]
    fn help_is_printed_for_each_spelling() {
        for argument in ["--help", "-h", "help"] {
            let want = (0, USAGE.to_owned(), String::new());
            assert_eq!(ran(&[argument], "", &[]), want);
        }
    }

    #[test]
    fn an_unknown_command_leaves_the_drawing_to_the_shell() {
        let missing = "dot-ui: missing subcommand (run|pick|table)\n";
        assert_eq!(ran(&[], "", &[]), (2, String::new(), missing.into()));
        for name in ["dashboard", "spin", ""] {
            let unknown = format!("dot-ui: unsupported subcommand: {name}\n");
            assert_eq!(ran(&[name], "", &[]), (2, String::new(), unknown));
        }
    }

    #[test]
    fn output_that_is_no_terminal_gets_plain_text() {
        let (step, table) = (r#"{"t":"step","id":"a","label":"A"}"#, "A");
        let terminal = [("TERM", "xterm-kitty")];
        let frame = "  ·  A\n\n  Done\n".to_owned();
        assert_eq!(ran(&["run"], step, &terminal), (0, frame, String::new()));
        let (status, table, _) = ran(&["table"], table, &terminal);
        assert!(status == 0 && table.contains("│ A │"), "{table}");
    }

    #[test]
    fn colour_forced_by_the_environment_reaches_the_output() {
        let forced = [("CLICOLOR_FORCE", "1"), ("DOT_UI_BORDER", "#ff0000")];
        assert!(ran(&["table"], "A", &forced).1.contains("\x1b[91m│\x1b[0m"));
        assert!(ran(&["run"], "", &forced).1.contains("Done\x1b[0m"));
    }

    #[test]
    fn a_list_needs_somebody_to_choose() {
        assert_eq!(
            ran(&["pick"], "a\n", &[]),
            (2, String::new(), String::new())
        );
    }

    #[test]
    fn output_that_cannot_be_written_is_an_error() {
        for command in ["run", "table", "version"] {
            // A file that is only open for reading, and a reader that left.
            let refusing: [(Box<dyn Write>, u8); 2] = [
                (Box::new(File::open("/dev/null").unwrap()), 1),
                (Box::new(UnixStream::pair().unwrap().0), 141),
            ];
            for (mut output, want) in refusing {
                let mut errors = Vec::new();
                let status = dispatch(
                    &[command.to_owned()],
                    Session {
                        environment: Environment::default(),
                        input: Box::new(&b"A"[..]),
                        output: &mut output,
                        output_is_terminal: false,
                        errors: &mut errors,
                        errors_are_terminal: false,
                    },
                );
                let errors = String::from_utf8(errors).unwrap();
                assert_eq!(status, want, "{command}: {errors}");
                let says_so = errors.starts_with(&format!("dot-ui {command}: "));
                assert_eq!(says_so, want == 1, "{command}: {errors:?}");
            }
        }
    }
}
