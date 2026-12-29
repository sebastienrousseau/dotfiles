// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The steps of a command: what the events add up to, and how it looks.

use crate::decide;
use crate::event::{Ending, Event, StepNews};
use crate::palette::Styles;
use crate::text::{self, painted, without_tabs};
use std::io::{self, Read, Write};

/// The frames of the spinner.
pub const SPINNER: [&str; 10] = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];

/// The cells between the widest label and the details.
const GAP: usize = 2;

/// How a step is doing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
enum State {
    Running = decide::RUNNING,
    Succeeded = decide::SUCCEEDED,
    Skipped = decide::SKIPPED,
    Failed = decide::FAILED,
    Warned = decide::WARNED,
    /// It turned out not to apply here, and is not shown.
    Hidden = decide::HIDDEN,
    /// A state this does not know, drawn as if it ran.
    Unknown = decide::UNKNOWN,
}

impl State {
    const fn is_shown(self) -> bool {
        decide::is_shown(self as u8)
    }

    /// The state `name` stands for in an event; `None` for "".
    fn named(name: &str) -> Option<Self> {
        Some(match name {
            "" => return None,
            "run" => Self::Running,
            "ok" => Self::Succeeded,
            "skip" => Self::Skipped,
            "fail" => Self::Failed,
            "warn" => Self::Warned,
            "na" => Self::Hidden,
            _ => Self::Unknown,
        })
    }
}

/// One step.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Step {
    id: String,
    label: String,
    state: State,
    detail: String,
}

impl Step {
    /// A step of which nothing but the name is known: it runs.
    const fn new(id: String) -> Self {
        Self {
            id,
            label: String::new(),
            state: State::Running,
            detail: String::new(),
        }
    }
}

/// What is known of a command: what its events add up to.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Steps {
    title: String,
    subtitle: String,
    known: Vec<Step>,
    widest_label: usize,
    current: i64,
    total: i64,
    waiting_for: String,
    ending: Option<Ending>,
}

impl Steps {
    /// Adds what `event` says.
    pub fn apply(&mut self, event: Event) {
        match event {
            Event::Header { title, subtitle } => (self.title, self.subtitle) = (title, subtitle),
            Event::Step(news) => self.apply_step(news),
            Event::Progress { current, total } => (self.current, self.total) = (current, total),
            Event::Wait(label) => self.waiting_for = label,
            Event::Done(ending) => {
                self.waiting_for.clear();
                self.ending = Some(ending);
            }
        }
    }

    /// Adds a step, or changes the one with the same id.
    fn apply_step(&mut self, news: StepNews) {
        self.waiting_for.clear();
        let state = State::named(&news.state);
        let known = self.known.iter().position(|step| step.id == news.id);
        if known.is_none() && state.is_some_and(|s| !s.is_shown()) {
            return;
        }
        let at = known.unwrap_or_else(|| {
            self.known.push(Step::new(news.id));
            self.known.len() - 1
        });
        let step = &mut self.known[at];
        step.state = state.unwrap_or(step.state);
        for (field, news) in [
            (&mut step.label, news.label),
            (&mut step.detail, news.detail),
        ] {
            if !news.is_empty() {
                *field = news;
            }
        }
        if step.state.is_shown() {
            self.widest_label = self.widest_label.max(label_width(&step.label));
        }
    }

    /// Ends the command, unless it said so itself.
    pub fn finish(&mut self) {
        self.ending.get_or_insert_default();
    }

    /// Whether the command ended.
    #[must_use]
    pub const fn is_finished(&self) -> bool {
        self.ending.is_some()
    }

    /// Whether a step failed.
    fn has_failure(&self) -> bool {
        self.known.iter().any(|step| step.state == State::Failed)
    }

    /// All of it as text, each line with its end; `spinner` stands for what is
    /// still running.
    #[must_use]
    pub fn frame(&self, styles: &Styles, spinner: &str) -> String {
        let mut parts = vec![self.heading(styles)];
        for step in self.known.iter().filter(|s| s.state.is_shown()) {
            parts.push(self.step_line(step, styles, spinner) + "\n");
        }
        if !self.waiting_for.is_empty() {
            let reason = painted(styles.detail, &self.waiting_for);
            parts.push(format!("  {}  {reason}\n", styles.accent.paint(spinner)));
        }
        if let Some(ending) = &self.ending {
            parts.push(format!("\n  {}\n", self.last_line(ending, styles)));
        } else if self.total > 0 {
            parts.push(format!("\n  {}\n", self.bar(styles)));
        }
        parts.concat()
    }

    /// The title and what follows it, or "" without a title.
    fn heading(&self, styles: &Styles) -> String {
        if self.title.is_empty() {
            return String::new();
        }
        let edge = styles.logo_edge.paint(" ");
        let title = painted(styles.logo, &self.title);
        let subtitle = if self.subtitle.is_empty() {
            String::new()
        } else {
            let about = painted(styles.detail, &format!("· {}", self.subtitle));
            format!(" {about}")
        };
        format!("\n  {edge}{title}{edge}{subtitle}\n\n")
    }

    /// One step: its symbol, its label and its detail.
    fn step_line(&self, step: &Step, styles: &Styles, spinner: &str) -> String {
        let (style, symbol) = match step.state {
            State::Succeeded => (styles.success, "✓"),
            State::Skipped => (styles.detail, "·"),
            State::Failed => (styles.error, "✗"),
            State::Warned => (styles.warning, "⚠"),
            State::Running | State::Hidden | State::Unknown => (styles.accent, spinner),
        };
        let label = without_tabs(&step.label)
            .split('\n')
            .map(|line| text::padded(line, self.widest_label + GAP))
            .collect::<Vec<_>>()
            .join("\n");
        let detail = if step.detail.is_empty() {
            String::new()
        } else {
            painted(styles.detail, &step.detail)
        };
        let line = format!("  {}  {label}{detail}", style.paint(symbol));
        line.trim_end_matches(' ').to_owned()
    }

    /// The last line. It is not a green one when a step failed, and it says
    /// how long it took only next to what was done.
    fn last_line(&self, ending: &Ending, styles: &Styles) -> String {
        let (style, result) = if self.has_failure() {
            (styles.error, "Finished with errors")
        } else {
            (styles.success, "Done")
        };
        if ending.summary.is_empty() {
            return style.paint(result);
        }
        let time = match ending.milliseconds {
            1.. => format!(" in {}", spoken(ending.milliseconds)),
            _ => String::new(),
        };
        let summary = painted(styles.detail, &format!("· {}", ending.summary));
        format!("{} {summary}", style.paint(&format!("{result}{time}")))
    }

    /// The progress bar. The events may say less than nothing is done, or more
    /// than everything.
    fn bar(&self, styles: &Styles) -> String {
        let number = |n: i64| u64::try_from(n).unwrap_or(0);
        let (current, total) = (self.current, self.total);
        let full = decide::filled(number(current), number(total));
        let cells = |n: u64| "━".repeat(usize::try_from(n).unwrap_or(0));
        format!(
            "{}{}  {}",
            styles.accent.paint(&cells(full)),
            styles.border.paint(&cells(decide::BAR - full)),
            styles.detail.paint(&format!("{current}/{total}")),
        )
    }
}

/// A time as people say it: 42ms, 3.2s, 4m 08s.
fn spoken(milliseconds: i64) -> String {
    let seconds = milliseconds / 1000;
    match milliseconds {
        ..1000 => format!("{milliseconds}ms"),
        1000..60_000 => format!("{seconds}.{}s", milliseconds % 1000 / 100),
        _ => format!("{}m {:02}s", seconds / 60, seconds % 60),
    }
}

/// The cells the widest line of `label` takes.
fn label_width(label: &str) -> usize {
    let lines = without_tabs(label);
    lines.split('\n').map(text::width).max().unwrap_or_default()
}

/// Reads every event of `input` and writes how it ended: for a file, a pipe,
/// or a test. What still ran by then is shown as skipped.
///
/// # Errors
///
/// When `output` cannot be written to.
pub fn draw_last_frame(
    styles: &Styles,
    input: impl Read,
    output: &mut dyn Write,
) -> io::Result<()> {
    let mut steps = Steps::default();
    for event in text::lines(input).filter_map(|line| Event::parse(&line)) {
        steps.apply(event);
    }
    steps.finish();
    for step in &mut steps.known {
        if decide::state_at_the_end(step.state as u8) == decide::SKIPPED {
            step.state = State::Skipped;
        }
    }
    output.write_all(steps.frame(styles, SPINNER[0]).as_bytes())?;
    output.flush()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The steps after these events.
    fn after(events: &[&str]) -> Steps {
        let mut steps = Steps::default();
        for event in events.iter().filter_map(|line| Event::parse(line)) {
            steps.apply(event);
        }
        steps
    }

    /// How that looks without colours.
    fn drawn(events: &[&str]) -> String {
        after(events).frame(&Styles::default(), SPINNER[0])
    }

    #[test]
    fn each_state_has_the_number_it_is_decided_by() {
        let names = ["run", "ok", "skip", "fail", "warn", "na", "new"];
        let numbers = names.map(|n| State::named(n).unwrap() as u8);
        assert_eq!(numbers, [0, 1, 2, 3, 4, 5, 6]);
    }

    /// Every part the view may show, whole.
    #[test]
    fn each_event_has_its_place_in_the_frame() {
        let bar = "━".repeat(24);
        let (half, none) = (format!("\n  {bar}  1/2\n"), format!("\n  {bar}  0/1\n"));
        let title = r#"{"t":"header","title":"T"}"#;
        for (events, want) in [
            (&[][..], ""),
            (&[title], "\n   T \n\n"),
            (
                &[r#"{"t":"header","title":"T","subtitle":"s"}"#],
                "\n   T  · s\n\n",
            ),
            (&[r#"{"t":"header","subtitle":"s"}"#], ""),
            (&[r#"{"t":"wait","label":"w"}"#], "  ⠋  w\n"),
            (&[r#"{"t":"progress","cur":1,"total":2}"#], &half),
            (&[r#"{"t":"progress","cur":1}"#], ""),
            (
                &[r#"{"t":"progress","cur":1,"total":2}"#, r#"{"t":"done"}"#],
                "\n  Done\n",
            ),
            (&[r#"{"t":"done","elapsed_ms":5}"#], "\n  Done\n"),
            (&[r#"{"t":"done","summary":"s"}"#], "\n  Done · s\n"),
            (
                &[r#"{"t":"done","summary":"s","elapsed_ms":5}"#],
                "\n  Done in 5ms · s\n",
            ),
            (
                &[r#"{"t":"done","summary":"s","elapsed_ms":92000}"#],
                "\n  Done in 1m 32s · s\n",
            ),
            (
                &[
                    r#"{"t":"step","id":"a","label":"A","state":"fail"}"#,
                    r#"{"t":"done","summary":"1 step failed","elapsed_ms":5}"#,
                ],
                "  ✗  A\n\n  Finished with errors in 5ms · 1 step failed\n",
            ),
            (
                &[
                    title,
                    r#"{"t":"step","id":"a","label":"A","state":"ok","detail":"d"}"#,
                    r#"{"t":"step","id":"b","label":"Bee"}"#,
                    r#"{"t":"step","id":"a","state":"na"}"#,
                    r#"{"t":"step","id":"c","label":"C","state":"warn","detail":"e"}"#,
                    r#"{"t":"step","id":"d","state":"skip"}"#,
                    r#"{"t":"wait","label":"w"}"#,
                    r#"{"t":"progress","total":1}"#,
                ],
                &format!("\n   T \n\n  ⠋  Bee\n  ⚠  C    e\n  ·\n  ⠋  w\n{none}"),
            ),
        ] {
            assert_eq!(drawn(events), want, "{events:?}");
        }
    }

    #[test]
    fn a_time_is_written_as_people_say_it() {
        for (milliseconds, want) in [
            (0, "0ms"),
            (999, "999ms"),
            (1000, "1.0s"),
            (3249, "3.2s"),
            (59_999, "59.9s"),
            (60_000, "1m 00s"),
            (92_000, "1m 32s"),
            (248_000, "4m 08s"),
            (3_600_000, "60m 00s"),
        ] {
            assert_eq!(spoken(milliseconds), want);
        }
    }

    #[test]
    fn news_of_a_known_step_changes_only_what_it_says() {
        let first = r#"{"t":"step","id":"a","label":"Old","detail":"why"}"#;
        let again = |news: &str| drawn(&[first, news]);
        assert_eq!(drawn(&[first]), "  ⠋  Old  why\n");
        assert_eq!(
            again(r#"{"t":"step","id":"a","state":"ok"}"#),
            "  ✓  Old  why\n"
        );
        assert_eq!(
            again(r#"{"t":"step","id":"a","label":"Renamed"}"#),
            "  ⠋  Renamed  why\n"
        );
        assert_eq!(
            again(r#"{"t":"step","id":"a","state":"odd","detail":"new"}"#),
            "  ⠋  Old  new\n"
        );
    }

    #[test]
    fn a_step_that_does_not_apply_is_never_shown() {
        let hidden = r#"{"t":"step","id":"a","label":"Long label","state":"na"}"#;
        assert_eq!(drawn(&[hidden]), "");
        let other = r#"{"t":"step","id":"b","label":"B","state":"ok","detail":"d"}"#;
        assert_eq!(drawn(&[hidden, other]), "  ✓  B  d\n");
        // One that applies after all keeps its place and its room.
        let events = [
            r#"{"t":"step","id":"a"}"#,
            hidden,
            r#"{"t":"step","id":"a","state":"ok","detail":"d"}"#,
        ];
        assert_eq!(drawn(&events), "  ✓  Long label  d\n");
    }

    #[test]
    fn a_step_or_the_end_clears_the_wait() {
        let wait = r#"{"t":"wait","label":"for it"}"#;
        assert!(drawn(&[wait]).contains("for it"));
        for next in [r#"{"t":"step","id":"a"}"#, r#"{"t":"done"}"#] {
            assert!(!drawn(&[wait, next]).contains("for it"), "{next}");
        }
    }

    #[test]
    fn the_bar_is_never_shorter_or_longer_than_itself() {
        let colours = [("TERM", "xterm-kitty")].into_iter().collect();
        let palette = crate::palette::Palette::load(&colours, crate::palette::Background::Dark);
        let styles = Styles::new(&palette, crate::terminal::Profile::TrueColour);
        for (current, total, full) in [
            (0, 10, 0),
            (1, 24, 1),
            (1, 25, 0),
            (5, 10, 12),
            (10, 10, 24),
            (30, 10, 24),
            (-1, 1, 0),
            (i64::MAX, 1, 24),
            (i64::MIN, i64::MAX, 0),
        ] {
            let mut steps = Steps::default();
            steps.apply(Event::Progress { current, total });
            let want = format!(
                "\n  {}{}  {}\n",
                styles.accent.paint(&"━".repeat(full)),
                styles.border.paint(&"━".repeat(24 - full)),
                styles.detail.paint(&format!("{current}/{total}"))
            );
            assert_eq!(steps.frame(&styles, ""), want, "{current}/{total}");
        }
    }

    #[test]
    fn labels_line_up_whatever_they_hold() {
        let events = [
            r#"{"t":"step","id":"a","label":"日本","state":"ok","detail":"d"}"#,
            r#"{"t":"step","id":"b","label":"a\tb","state":"ok","detail":"d"}"#,
            r#"{"t":"step","id":"c","label":"x\ny","state":"ok","detail":"d"}"#,
        ];
        assert_eq!(
            drawn(&events),
            "  ✓  日本    d\n  ✓  a    b  d\n  ✓  x       \ny       d\n"
        );
    }

    #[test]
    fn a_still_frame_has_nothing_running() {
        let input = concat!(
            r#"{"t":"step","id":"a","label":"Alpha","state":"ok","detail":"done"}"#,
            "\nno event\n",
            r#"{"t":"step","id":"b","label":"Beta","detail":"working"}"#,
        );
        let mut output = Vec::new();
        draw_last_frame(&Styles::default(), input.as_bytes(), &mut output).unwrap();
        let want = "  ✓  Alpha  done\n  ·  Beta   working\n\n  Done\n";
        assert_eq!(String::from_utf8(output).unwrap(), want);
    }
}
