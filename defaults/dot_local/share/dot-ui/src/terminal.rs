// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the terminal can show, and whether it is dark or light.

use crate::palette::Background;
use petitcarnets::{Backend, Environment, Input, Rgb, Terminal};
use std::process::Command;
use std::sync::mpsc;
use std::time::{Duration, Instant};

/// How many colours a terminal shows.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Profile {
    /// None, and no bold either.
    Plain,
    /// The 16 a terminal's own theme sets.
    Ansi,
    /// The 256 colours of xterm.
    Ansi256,
    /// Every one of 24 bits.
    TrueColour,
}

/// Terminals known to show every colour, by the whole of their `TERM`.
const TRUE_COLOUR: [&str; 6] = [
    "alacritty",
    "contour",
    "rio",
    "wezterm",
    "xterm-ghostty",
    "xterm-kitty",
];

impl Profile {
    /// The colours that may be written, to a terminal or not, by what the
    /// environment says: `NO_COLOR`, `CLICOLOR`, `CLICOLOR_FORCE`, `CI`,
    /// `TERM` and `COLORTERM`.
    ///
    /// ```
    /// use dot_ui::terminal::Profile;
    ///
    /// let env = [("TERM", "xterm-256color")].into_iter().collect();
    /// assert_eq!(Profile::detect(true, &env), Profile::Ansi256);
    /// assert_eq!(Profile::detect(false, &env), Profile::Plain);
    /// ```
    #[must_use]
    pub fn detect(is_terminal: bool, environment: &Environment) -> Self {
        let is_forced = !["", "0"].contains(&environment.var("CLICOLOR_FORCE"));
        let is_off = environment.var("CLICOLOR") == "0" && !is_forced;
        if !environment.var("NO_COLOR").is_empty() || is_off {
            return Self::Plain;
        }
        let shown = if is_terminal && environment.var("CI").is_empty() {
            Self::of_terminal(environment)
        } else {
            Self::Plain
        };
        if is_forced && shown == Self::Plain {
            Self::Ansi
        } else {
            shown
        }
    }

    /// The colours the terminal that the environment names shows.
    fn of_terminal(environment: &Environment) -> Self {
        let term = environment.var("TERM");
        // GNU screen passes no more than 256 colours on; tmux does.
        let is_screen = term.starts_with("screen") && environment.var("TERM_PROGRAM") != "tmux";
        match environment.var("COLORTERM").to_lowercase().as_str() {
            _ if environment.var("GOOGLE_CLOUD_SHELL") == "true" => Self::TrueColour,
            "24bit" | "truecolor" if is_screen => Self::Ansi256,
            "24bit" | "truecolor" => Self::TrueColour,
            "yes" | "true" => Self::Ansi256,
            _ => Self::of_name(term),
        }
    }

    /// The colours a `TERM` stands for.
    fn of_name(term: &str) -> Self {
        if TRUE_COLOUR.contains(&term) {
            Self::TrueColour
        } else if term.contains("256color") {
            Self::Ansi256
        } else if ["linux", "xterm"].contains(&term)
            || term.contains("color")
            || term.contains("ansi")
        {
            Self::Ansi
        } else {
            Self::Plain
        }
    }
}

/// The user pressed Ctrl-C.
#[derive(Debug, PartialEq, Eq)]
pub struct Interrupted;

/// How long a terminal may take to say its background. One that knows the
/// question answers at once; one that does not answers the next, which all do.
const PATIENCE: Duration = Duration::from_secs(1);

/// Asks for the background's colour (OSC 11), then for what the terminal is
/// (DA1): the answer to the second says that there is none to the first.
const QUESTION: &[u8] = b"\x1b]11;?\x1b\\\x1b[c";

/// Whether the terminal's background is dark or light: what it answers, else
/// what `COLORFGBG` says, else dark.
///
/// # Errors
///
/// [`Interrupted`] when Ctrl-C was pressed while it was asked.
pub fn background(environment: &Environment) -> Result<Background, Interrupted> {
    if !can_answer(environment) || !is_in_foreground() {
        return Ok(stated_background(environment));
    }
    let answer = ask(&mut Terminal::new(), PATIENCE)?;
    Ok(answer.map_or_else(|| stated_background(environment), Background::of))
}

/// Whether a terminal of this name can say its background: tmux and screen
/// may be shown in more than one terminal at once.
#[must_use]
pub fn can_answer(environment: &Environment) -> bool {
    let term = environment.var("TERM");
    !["screen", "tmux", "dumb"]
        .iter()
        .any(|t| term.starts_with(t))
}

/// What `COLORFGBG` says, `15;0` for white on black.
#[must_use]
pub fn stated_background(environment: &Environment) -> Background {
    let stated = environment.var("COLORFGBG").rsplit_once(';');
    match stated.and_then(|(_, colour)| colour.parse::<u8>().ok()) {
        Some(7..) => Background::Light,
        _ => Background::Dark,
    }
}

/// Whether this process may use the terminal. One in the background would be
/// stopped by the system for trying.
fn is_in_foreground() -> bool {
    let groups = groups(ABOUT_US);
    let mut groups = groups.split_whitespace();
    let own = groups.next();
    own.is_some() && own == groups.next()
}

/// Where Linux tells a process about itself.
const ABOUT_US: &str = "/proc/self/stat";

/// The group of this process and the one that has the terminal, as `file`
/// says; where there is no such file, `ps` does.
fn groups(file: &str) -> String {
    std::fs::read_to_string(file).map_or_else(
        |_| {
            let id = std::process::id().to_string();
            let ps = Command::new("ps")
                .args(["-o", "pgid=,tpgid=", "-p", &id])
                .output();
            let said = ps.map(|out| out.stdout).unwrap_or_default();
            String::from_utf8_lossy(&said).into_owned()
        },
        // "pid (name) state ppid pgrp session tty tpgid ...", and the name
        // may hold spaces and brackets.
        |stat| {
            let after = stat.rsplit(')').next().unwrap_or_default();
            let fields: Vec<&str> = after.split_whitespace().collect();
            [2, 5].map(|i| *fields.get(i).unwrap_or(&"")).join(" ")
        },
    )
}

/// Asks `terminal` for its background; `None` when it does not say.
fn ask(terminal: &mut impl Backend, patience: Duration) -> Result<Option<Rgb>, Interrupted> {
    let (sender, answers) = mpsc::channel();
    let asked = terminal.enter().and_then(|()| {
        terminal.start_input(Box::new(move |input| sender.send(input).is_ok()));
        let output = terminal.output();
        output.write_all(QUESTION).and_then(|()| output.flush())
    });
    let answer = asked.map_or(Ok(None), |()| wait_for_answer(&answers, patience));
    // What cannot be put back cannot be told either: the terminal is gone.
    let _ = terminal.leave();
    answer
        .inspect_err(|key| {
            // The terminal sent Ctrl-C as a key, to this program alone: the
            // script that runs it is to stop too.
            if *key == Stop::Key {
                let _ = Command::new("sh").args(["-c", "kill -INT 0"]).status();
            }
        })
        .map_err(|_| Interrupted)
}

/// How Ctrl-C arrived.
#[derive(Debug, PartialEq, Eq)]
enum Stop {
    /// As a key.
    Key,
    /// As a signal, which the whole process group gets.
    Signal,
}

/// The background among `answers`, up to the answer that all terminals give.
fn wait_for_answer(
    answers: &mpsc::Receiver<Input>,
    patience: Duration,
) -> Result<Option<Rgb>, Stop> {
    let end = Instant::now() + patience;
    let mut colour = None;
    while let Ok(input) = answers.recv_timeout(end.saturating_duration_since(Instant::now())) {
        match input {
            Input::BackgroundColor(rgb) => colour = Some(rgb),
            Input::PrimaryDeviceAttributes(_) => break,
            Input::Interrupt => return Err(Stop::Signal),
            Input::KeyPress(key) if key == "ctrl+c" => return Err(Stop::Key),
            _ => {}
        }
    }
    Ok(colour)
}

#[cfg(test)]
mod tests {
    use super::*;
    use petitcarnets::testing::TestBackend;

    fn environment(variables: &[(&str, &str)]) -> Environment {
        variables.iter().copied().collect()
    }

    #[test]
    fn the_environment_says_how_many_colours_there_are() {
        use Profile::{Ansi, Ansi256, Plain, TrueColour};
        for (variables, want) in [
            (&[][..], Plain),
            (&[("TERM", "xterm")], Ansi),
            (&[("TERM", "linux")], Ansi),
            (&[("TERM", "rxvt-color")], Ansi),
            (&[("TERM", "ansi")], Ansi),
            (&[("TERM", "vt100")], Plain),
            (&[("TERM", "xterm-256color")], Ansi256),
            (&[("TERM", "xterm-kitty")], TrueColour),
            (&[("TERM", "xterm"), ("COLORTERM", "TrueColor")], TrueColour),
            (&[("TERM", "screen"), ("COLORTERM", "24bit")], Ansi256),
            (
                &[
                    ("TERM", "screen"),
                    ("COLORTERM", "24bit"),
                    ("TERM_PROGRAM", "tmux"),
                ],
                TrueColour,
            ),
            (&[("TERM", "xterm"), ("COLORTERM", "yes")], Ansi256),
            (&[("GOOGLE_CLOUD_SHELL", "true")], TrueColour),
            (&[("TERM", "xterm-kitty"), ("NO_COLOR", "1")], Plain),
            (&[("TERM", "xterm-kitty"), ("CLICOLOR", "0")], Plain),
            (&[("TERM", "xterm-kitty"), ("CI", "true")], Plain),
        ] {
            assert_eq!(
                Profile::detect(true, &environment(variables)),
                want,
                "{variables:?}"
            );
        }
    }

    #[test]
    fn colour_can_be_forced_without_a_terminal() {
        let detect = |variables| Profile::detect(false, &environment(variables));
        assert_eq!(detect(&[("TERM", "xterm-kitty")]), Profile::Plain);
        assert_eq!(detect(&[("CLICOLOR_FORCE", "1")]), Profile::Ansi);
        assert_eq!(detect(&[("CLICOLOR_FORCE", "0")]), Profile::Plain);
        assert_eq!(
            detect(&[("CLICOLOR_FORCE", "1"), ("CLICOLOR", "0")]),
            Profile::Ansi
        );
        assert_eq!(
            detect(&[("CLICOLOR_FORCE", "1"), ("NO_COLOR", "1")]),
            Profile::Plain
        );
    }

    #[test]
    fn a_terminal_that_says_only_what_it_is_ends_the_wait() {
        let (sender, answers) = mpsc::channel();
        sender
            .send(Input::PrimaryDeviceAttributes(Vec::new()))
            .unwrap();
        let start = Instant::now();
        let patience = Duration::from_secs(5);
        assert!(matches!(wait_for_answer(&answers, patience), Ok(None)));
        assert!(start.elapsed() < patience);
    }

    #[test]
    fn ps_and_the_system_name_the_same_groups() {
        let words = |file| {
            let groups = groups(file);
            groups.split_whitespace().map(str::to_owned).collect()
        };
        let (by_ps, by_file): (Vec<_>, Vec<_>) = (words("/no/such/file"), words(ABOUT_US));
        assert_eq!(by_ps.len(), 2, "{by_ps:?}");
        assert_eq!(by_ps[0], by_file[0]);
    }

    #[test]
    fn a_terminal_that_cannot_be_asked_is_taken_at_its_word() {
        for (stated, want) in [
            ("", Background::Dark),
            ("15;0", Background::Dark),
            ("0;15", Background::Light),
            ("0;default;7", Background::Light),
            ("0;default", Background::Dark),
            ("15", Background::Dark),
        ] {
            let env = environment(&[("TERM", "tmux-256color"), ("COLORFGBG", stated)]);
            assert_eq!(background(&env), Ok(want), "{stated:?}");
        }
    }

    #[test]
    fn a_terminal_says_its_background() {
        let asked = |bytes: &[u8]| {
            let mut terminal = TestBackend::new(80, 24).bytes(bytes);
            let answer = ask(&mut terminal, Duration::from_secs(10));
            assert_eq!(terminal.screen().raw().as_bytes(), QUESTION);
            answer
        };
        let white = asked(b"\x1b]11;rgb:ffff/ffff/ffff\x1b\\\x1b[?62;22c");
        assert_eq!(white, Ok(Some(Rgb::new(255, 255, 255))));
        assert_eq!(asked(b"x\x1b[?1;2c"), Ok(None), "it knows no colours");
    }

    #[test]
    fn a_silent_terminal_is_not_waited_for_long() {
        let answer = ask(&mut TestBackend::new(80, 24), Duration::from_millis(20));
        assert_eq!(answer, Ok(None));
    }

    #[test]
    fn an_interrupt_ends_the_question() {
        let mut terminal = TestBackend::new(80, 24).inputs([Input::Interrupt]);
        let answer = ask(&mut terminal, Duration::from_secs(10));
        assert_eq!(answer, Err(Interrupted));
    }
}
