// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! How long each feature of `dot-ui` takes, with a limit: `cargo bench`
//! prints the median of each and ends with status 1 when one is over.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use dot_ui::pick::Picker;
use dot_ui::{Session, dispatch};
use petitcarnets::testing::TestProgram;
use petitcarnets::{Environment, Key, KeyCode};
use std::fmt::Write as _;
use std::process::ExitCode;
use std::time::{Duration, Instant};

/// The features that were timed, and whether any took too long.
struct Report {
    /// `cargo bench` measures; `cargo test --benches` only runs each once,
    /// since a build for tests says nothing about time.
    measures: bool,
    /// How many times slower than a desktop this machine may be, from
    /// `DOT_BENCH_SLOWER`; each limit is multiplied by it.
    slower: u32,
    is_over: bool,
}

impl Report {
    fn new() -> Self {
        let measures = std::env::args().any(|word| word == "--bench");
        println!("{:<44} {:>10} {:>10}", "FEATURE", "MEDIAN", "LIMIT");
        Self {
            measures,
            slower: std::env::var("DOT_BENCH_SLOWER").map_or(1, |times| {
                times.parse().expect("DOT_BENCH_SLOWER is a whole number")
            }),
            is_over: false,
        }
    }

    /// Times `run` over and over; it gives the time of what counts.
    fn time(&mut self, name: &str, limit: Duration, mut run: impl FnMut() -> Duration) {
        let limit = limit * self.slower;
        let rounds = if self.measures { 21 } else { 1 };
        let mut times: Vec<Duration> = (0..rounds).map(|_| run()).collect();
        times.sort_unstable();
        let median = times[rounds / 2];
        let is_over = self.measures && median > limit;
        self.is_over |= is_over;
        let end = if is_over { "  too slow" } else { "" };
        println!("{name:<44} {median:>10.1?} {limit:>10.1?}{end}");
    }
}

/// The time `work` takes.
fn timed<T>(work: impl FnOnce() -> T) -> Duration {
    let start = Instant::now();
    std::hint::black_box(work());
    start.elapsed()
}

/// So many tenths of a millisecond. The limits are two to three times what
/// was measured on a desktop at work.
const fn tenths(number: u64) -> Duration {
    Duration::from_micros(number * 100)
}

/// Runs a command as a script does, with `input` on a pipe.
fn command(name: &str, input: &str) -> Duration {
    let input = Box::new(std::io::Cursor::new(input.to_owned()));
    let (mut output, mut errors) = (Vec::new(), Vec::new());
    let time = timed(|| {
        let session = Session {
            environment: Environment::default(),
            input,
            output: &mut output,
            output_is_terminal: false,
            errors: &mut errors,
            errors_are_terminal: false,
        };
        assert_eq!(dispatch(&[name.to_owned()], session), 0);
    });
    assert!(output.len() > 1000, "it drew something");
    time
}

fn main() -> ExitCode {
    let mut report = Report::new();

    let rows = "tool\tversion 1.2.3\tinstalled\n".repeat(1000);
    report.time("table: 1,000 rows", tenths(20), || command("table", &rows));

    let mut events = String::new();
    for n in 0..200 {
        for state in ["running", "ok"] {
            let _ = writeln!(
                events,
                r#"{{"t":"step","id":"{n}","label":"Step {n}","state":"{state}"}}"#
            );
        }
    }
    report.time("run: 200 steps, 400 events", tenths(15), || {
        command("run", &events)
    });

    let choices: Vec<String> = (0..5000).map(|n| format!("choice number {n}")).collect();
    report.time("pick: the first frame of 5,000 choices", tenths(10), || {
        let choices = choices.clone();
        timed(|| {
            let picker = Picker::new("H".into(), String::new(), choices, Environment::default());
            TestProgram::new(picker, 100, 40)
        })
    });
    let picker = Picker::new("H".into(), String::new(), choices, Environment::default());
    let mut list = TestProgram::new(picker, 100, 40);
    report.time("pick: one letter among 5,000 choices", tenths(7), || {
        let time = timed(|| list.type_text("9"));
        list.press(Key::new(KeyCode::Backspace));
        time
    });

    ExitCode::from(u8::from(report.is_over))
}
