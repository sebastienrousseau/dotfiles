// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The steps while they run, drawn where the cursor is.
//!
//! It takes no keys and leaves the terminal's mode alone: Ctrl-C reaches the
//! script that sends the events, and what that script is running, as it does
//! without us.

use crate::event::Event;
use crate::palette::Styles;
use crate::steps::{SPINNER, Steps};
use crate::text;
use petitcarnets::{
    Backend, Cmd, Cursor, Error, Input, InputSink, Model, Msg, Program, Size, Terminal,
    TerminalMode, View, quit, tick,
};
use std::io::{self, Read, Write};
use std::thread;
use std::time::Duration;

/// How long each frame of the spinner stays.
const SPIN: Duration = Duration::from_nanos(1_000_000_000 / 12);

/// How often the size of the window is looked up. Only a program that watches
/// for signals is told when it changes.
const LOOK: Duration = Duration::from_millis(250);

/// What happens while the steps are shown.
#[derive(Debug)]
enum News {
    Event(Event),
    EndOfInput,
    Spin,
}

/// The steps on the screen.
struct Live {
    styles: Styles,
    steps: Steps,
    spinner: usize,
}

impl Live {
    fn new(styles: &Styles) -> Self {
        Self {
            styles: *styles,
            steps: Steps::default(),
            spinner: 0,
        }
    }
}

impl Model for Live {
    type Msg = News;

    fn init(&mut self) -> Cmd<News> {
        tick(SPIN, |_| News::Spin)
    }

    fn update(&mut self, message: Msg<News>) -> Cmd<News> {
        match message {
            // The end is the end, whatever was on its way behind it.
            _ if self.steps.is_finished() => {}
            Msg::App(News::Event(event)) => self.steps.apply(event),
            Msg::App(News::EndOfInput) => self.steps.finish(),
            Msg::App(News::Spin) => {
                self.spinner = (self.spinner + 1) % SPINNER.len();
                return tick(SPIN, |_| News::Spin);
            }
            _ => {}
        }
        if self.steps.is_finished() {
            quit()
        } else {
            Cmd::none()
        }
    }

    fn view(&self) -> View {
        let frame = self.steps.frame(&self.styles, SPINNER[self.spinner]);
        let frame = frame.strip_suffix('\n').unwrap_or(&frame);
        // The cursor stays visible: Ctrl-C ends this at once, and nothing
        // would show it again.
        let last = u16::try_from(frame.matches('\n').count()).unwrap_or(u16::MAX);
        View::new(frame).with_cursor(Cursor::new(0, last))
    }
}

/// Where the steps are drawn: a terminal that is only written to.
struct WriteOnly<'a> {
    output: &'a mut dyn Write,
    size: fn() -> Size,
}

impl Backend for WriteOnly<'_> {
    fn enter(&mut self) -> io::Result<()> {
        Ok(())
    }

    /// The program has flushed its last frame.
    fn leave(&mut self) -> io::Result<()> {
        Ok(())
    }

    fn size(&mut self) -> io::Result<Size> {
        Ok((self.size)())
    }

    fn start_input(&mut self, sink: InputSink) {
        let size = self.size;
        thread::spawn(move || {
            let mut last = size();
            loop {
                thread::sleep(LOOK);
                let now = size();
                if now != last && !sink(Input::Resize(now)) {
                    return;
                }
                last = now;
            }
        });
    }

    fn output(&mut self) -> &mut dyn Write {
        self.output
    }

    /// The modes are all about keys, the mouse and pastes, which are not read.
    fn set_mode(&mut self, _: TerminalMode, _: bool) -> io::Result<()> {
        Ok(())
    }
}

/// The size of the window standard output shows.
fn window() -> Size {
    // The terminal answers with a guess when it cannot say.
    Terminal::new().size().unwrap_or(Size::new(80, 24))
}

/// Draws the events of `input` on the terminal `output` as they come, until
/// one says that it is done or there are no more.
///
/// # Errors
///
/// When the terminal cannot be written to.
pub fn draw(
    styles: &Styles,
    input: Box<dyn Read + Send>,
    output: &mut dyn Write,
) -> io::Result<()> {
    let program = Program::new(Live::new(styles));
    let sender = program.sender();
    thread::spawn(move || {
        let mut events = text::lines(input).filter_map(|line| Event::parse(&line));
        // Nobody listens any more once the drawing has ended.
        let _ =
            events.all(|event| sender.send(News::Event(event))) && sender.send(News::EndOfInput);
    });
    let screen = WriteOnly {
        output,
        size: window,
    };
    program.run_with(screen).map(drop).map_err(why)
}

/// What the terminal said, or what else ended it.
fn why(error: Error) -> io::Error {
    match error {
        Error::Io(error) => error,
        other => io::Error::other(other),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use petitcarnets::testing::TestProgram;

    fn live() -> TestProgram<Live> {
        TestProgram::new(Live::new(&Styles::default()), 40, 10)
    }

    fn event(line: &str) -> News {
        News::Event(Event::parse(line).expect("an event"))
    }

    #[test]
    fn an_error_of_the_terminal_keeps_its_kind() {
        let closed = why(Error::Io(io::ErrorKind::BrokenPipe.into()));
        assert_eq!(closed.kind(), io::ErrorKind::BrokenPipe);
        assert_eq!(why(Error::Killed).to_string(), "program was killed");
    }

    #[test]
    fn a_step_changes_in_place_while_it_runs() {
        let mut live = live();
        live.send(event(r#"{"t":"step","id":"a","label":"Alpha"}"#));
        assert_eq!(live.screen().text(), "  ⠋  Alpha");
        live.advance(SPIN * 2);
        assert_eq!(live.screen().text(), "  ⠹  Alpha", "the spinner turns");
        live.advance(SPIN * 8);
        assert_eq!(live.screen().text(), "  ⠋  Alpha", "and starts again");
        live.send(event(
            r#"{"t":"step","id":"a","state":"ok","detail":"done"}"#,
        ));
        assert_eq!(live.screen().text(), "  ✓  Alpha  done");
        assert!(!live.is_finished());
    }

    #[test]
    fn the_done_event_ends_the_live_view() {
        let mut live = live();
        live.send(event(r#"{"t":"done","summary":"all of it"}"#));
        assert!(live.is_finished());
        assert_eq!(live.final_screen().text(), "\n  Done · all of it");
    }

    #[test]
    fn the_end_of_the_input_ends_the_live_view() {
        let mut live = live();
        live.send(News::EndOfInput);
        assert!(live.is_finished());
        assert_eq!(live.final_screen().text(), "\n  Done");
    }

    #[test]
    fn no_key_reaches_the_live_view() {
        let mut live = live();
        live.type_text("q");
        live.press(petitcarnets::Key::ctrl('c'));
        assert!(!live.is_finished());
    }

    #[test]
    fn the_cursor_stays_visible_below_the_steps() {
        let mut live = live();
        assert!(live.screen().cursor_visible());
        live.send(event(r#"{"t":"progress","cur":1,"total":2}"#));
        assert!(live.screen().cursor_visible());
        assert_eq!(live.screen().cursor(), (0, 1));
    }

    #[test]
    fn events_are_drawn_until_the_last() {
        let input = concat!(
            r#"{"t":"header","title":"dot theme"}"#,
            "\nno event\n",
            r#"{"t":"done","summary":"reloaded it"}"#,
            "\n",
            r#"{"t":"wait","label":"too late"}"#,
        );
        let mut output = Vec::new();
        draw(&Styles::default(), Box::new(input.as_bytes()), &mut output).unwrap();
        let output = String::from_utf8(output).unwrap();
        assert!(output.contains("reloaded it"), "{output:?}");
        assert!(!output.contains("too late"), "{output:?}");
        assert!(
            !output.contains("\x1b[?2004"),
            "it takes no keys: {output:?}"
        );
        assert!(output.ends_with("\x1b[?25h\r\n\x1b[J") || output.ends_with('\n'));
    }

    #[test]
    fn a_live_view_says_when_it_cannot_write() {
        let mut nothing: &mut [u8] = &mut [];
        let input = Box::new(&br#"{"t":"done"}"#[..]);
        let drawn = draw(&Styles::default(), input, &mut nothing);
        assert_eq!(drawn.unwrap_err().kind(), io::ErrorKind::WriteZero);
    }

    #[test]
    fn steps_without_a_last_event_end_with_the_input() {
        let input = r#"{"t":"step","id":"a","label":"Alpha"}"#;
        let mut output = Vec::new();
        let styles = Styles::default();
        draw(&styles, Box::new(input.as_bytes()), &mut output).unwrap();
        assert!(String::from_utf8_lossy(&output).contains("Alpha"));
    }

    #[test]
    fn a_resized_window_is_noticed() {
        use std::sync::atomic::{AtomicU16, Ordering};
        use std::sync::mpsc;
        static WIDTH: AtomicU16 = AtomicU16::new(80);
        let mut output = Vec::new();
        let mut screen = WriteOnly {
            output: &mut output,
            size: || Size::new(WIDTH.load(Ordering::SeqCst), 24),
        };
        let (sender, sizes) = mpsc::channel();
        screen.start_input(Box::new(move |input| sender.send(input).is_ok()));
        let quiet = sizes.recv_timeout(LOOK * 2);
        assert!(quiet.is_err(), "nothing changed: {quiet:?}");
        for width in [100, 90] {
            WIDTH.store(width, Ordering::SeqCst);
            let news = sizes.recv_timeout(LOOK * 40);
            assert_eq!(news, Ok(Input::Resize(Size::new(width, 24))));
        }
    }
}
