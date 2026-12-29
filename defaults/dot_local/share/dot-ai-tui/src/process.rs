// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! An agent's process: lines in, lines out, and its last words.
//!
//! It is always started by `dot`, which puts it in the sandbox and under the
//! policy. Nothing here waits: reading and writing have threads of their own,
//! so that an agent that does not read cannot stop the screen.

use std::collections::VecDeque;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::process::CommandExt;
use std::process::{Child, Command, ExitStatus, Stdio};
use std::sync::mpsc::{Sender, channel};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;
use std::time::Duration;

/// What comes from a process.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Signal {
    /// A line it wrote.
    Line(String),
    /// It is gone. `None` when it went well, else the last it said about it.
    Ended(Option<String>),
}

/// How many of its last error lines are kept.
const LAST_WORDS: usize = 5;

/// The most bytes of a line that are kept.
const LINE: u64 = 64 << 20;

/// A running process. Dropped, it is told to end.
pub struct Process {
    child: Arc<Mutex<Child>>,
    lines: Option<Sender<String>>,
}

impl Process {
    /// Starts `program` with `words` in `folder`; `tell` hears of each line and
    /// of the end, from another thread.
    ///
    /// # Errors
    ///
    /// What the system says when it cannot start.
    pub fn start(
        program: &str,
        words: &[String],
        folder: &str,
        tell: impl Fn(Signal) + Send + 'static,
    ) -> std::io::Result<Self> {
        let mut child = Command::new(program)
            .args(words)
            .current_dir(folder)
            .env("DOT_AI_RAW", "1")
            .env("DOT_AGENT_NO_TMUX", "1")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            // Not in the group that has the terminal: the keys are for the
            // screen, and one that reads them there is stopped.
            .process_group(0)
            .spawn()?;
        let (stdin, stdout, stderr) =
            (child.stdin.take(), child.stdout.take(), child.stderr.take());
        let (lines, to_write) = channel::<String>();
        thread::spawn(move || {
            let Some(mut stdin) = stdin else { return };
            for line in to_write {
                if stdin
                    .write_all(line.as_bytes())
                    .and_then(|()| stdin.flush())
                    .is_err()
                {
                    return;
                }
            }
        });
        let words = thread::spawn(move || stderr.map(last_words).unwrap_or_default());
        let child = Arc::new(Mutex::new(child));
        let ended = Arc::clone(&child);
        thread::spawn(move || {
            if let Some(stdout) = stdout {
                each_line(stdout, LINE, |line| tell(Signal::Line(line)));
            }
            let status = wait(&ended);
            let said = words.join().unwrap_or_default();
            tell(Signal::Ended(match status {
                Ok(status) if status.success() => None,
                Ok(status) if said.is_empty() => Some(format!("It ended with {status}.")),
                Ok(_) => Some(said),
                Err(error) => Some(error.to_string()),
            }));
        });
        Ok(Self {
            child,
            lines: Some(lines),
        })
    }

    /// Writes `line` to it. To one that is gone, this does nothing: its end
    /// is told by [`Signal::Ended`].
    pub fn write(&self, line: &str) {
        if let Some(lines) = &self.lines {
            let _ = lines.send(format!("{line}\n"));
        }
    }

    /// Closes its input: it has all it will get.
    pub fn finish_input(&mut self) {
        self.lines = None;
    }

    /// Ends it now.
    pub fn end(&self) {
        let _ = self
            .child
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .kill();
    }
}

/// Waits for its end without keeping hold of it: one that closed its output
/// and lives on can still be ended.
fn wait(child: &Mutex<Child>) -> std::io::Result<ExitStatus> {
    loop {
        let status = child
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .try_wait()?;
        if let Some(status) = status {
            return Ok(status);
        }
        thread::sleep(Duration::from_millis(20));
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        self.lines = None;
        self.end();
    }
}

/// Tells each line of `from`, and of a longer one its first `most` bytes: one
/// that never ends must not fill the memory.
fn each_line(from: impl Read, most: u64, mut tell: impl FnMut(String)) {
    let mut from = BufReader::new(from);
    let mut bytes = Vec::new();
    while matches!(from.by_ref().take(most).read_until(b'\n', &mut bytes), Ok(n) if n > 0) {
        if !bytes.ends_with(b"\n") {
            let _ = from.skip_until(b'\n');
        }
        let line = String::from_utf8_lossy(&bytes);
        tell(line.trim_end_matches(['\n', '\r']).to_owned());
        bytes.clear();
    }
}

fn last_words(from: impl Read) -> String {
    let mut last = VecDeque::new();
    each_line(from, LINE, |line| {
        if line.trim().is_empty() {
            return;
        }
        if last.len() == LAST_WORDS {
            last.pop_front();
        }
        last.push_back(line);
    });
    Vec::from(last).join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc::Receiver;

    fn shell(script: &str) -> (Process, Receiver<Signal>) {
        let (to, from) = channel();
        let words = ["-c".to_owned(), script.to_owned()];
        let tell = move |signal| {
            let _ = to.send(signal);
        };
        (Process::start("sh", &words, "/", tell).unwrap(), from)
    }

    fn next(from: &Receiver<Signal>) -> Signal {
        from.recv_timeout(Duration::from_secs(20)).unwrap()
    }

    #[test]
    fn lines_go_both_ways_until_the_input_ends() {
        let (mut p, from) = shell("while read -r l; do echo \"got $l\"; done");
        p.write("one");
        assert_eq!(next(&from), Signal::Line("got one".into()));
        p.write("two");
        assert_eq!(next(&from), Signal::Line("got two".into()));
        p.finish_input();
        assert_eq!(next(&from), Signal::Ended(None));
        p.write("late");
    }

    #[test]
    fn a_failed_process_leaves_its_last_words() {
        let (_p, from) = shell("for i in 1 2 3 4 5 6; do echo $i >&2; done; echo >&2; exit 3");
        assert_eq!(next(&from), Signal::Ended(Some("2\n3\n4\n5\n6".into())));
        let (_p, from) = shell("exit 3");
        assert!(matches!(next(&from), Signal::Ended(Some(s)) if s.contains('3')));
    }

    #[test]
    fn a_dropped_process_is_ended() {
        let (p, from) = shell("exec sleep 60");
        drop(p);
        assert!(matches!(next(&from), Signal::Ended(Some(_))));
    }

    #[test]
    fn a_process_that_closed_its_output_can_still_be_ended() {
        let (p, from) = shell("exec sleep 60 >&- 2>&-");
        thread::sleep(Duration::from_millis(200));
        p.end();
        assert!(matches!(next(&from), Signal::Ended(Some(_))));
    }

    #[test]
    fn a_program_that_is_not_there_is_an_error() {
        assert!(Process::start("/no/such/program", &[], "/", |_| ()).is_err());
    }

    #[test]
    fn bytes_that_are_no_text_do_not_end_the_reading() {
        let (_p, from) = shell("printf 'a\\377\\r\\nlast'");
        assert_eq!(next(&from), Signal::Line("a\u{FFFD}".into()));
        assert_eq!(next(&from), Signal::Line("last".into()));
    }

    #[test]
    fn a_line_without_an_end_does_not_fill_the_memory() {
        let mut lines = Vec::new();
        let text = "short\n0123456789abcdef\r\n\nlast";
        each_line(text.as_bytes(), 10, |line| lines.push(line));
        assert_eq!(lines, ["short", "0123456789", "", "last"]);
    }

    #[test]
    fn an_agent_is_not_in_the_group_that_has_the_terminal() {
        let (_p, from) = shell("ps -o pgid= -p $$ | tr -d ' '; echo $$");
        assert_eq!(next(&from), next(&from));
    }
}
