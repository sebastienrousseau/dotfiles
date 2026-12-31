// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! An agent's process: lines in, lines out, and its last words.
//!
//! It is always started by `dot`, which puts it in the sandbox and under the
//! policy. Nothing here waits: reading and writing have threads of their own,
//! so that an agent that does not read cannot stop the screen.

use std::collections::VecDeque;
use std::io::{BufRead, BufReader, ErrorKind, Read, Write};
use std::os::unix::process::CommandExt;
use std::process::{Child, ChildStdin, Command, ExitStatus, Stdio};
use std::sync::mpsc::{Sender, channel};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread;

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

/// Ends all of the group it leads, the agent and whatever the agent started,
/// once its input closes: when this program lets go of it, and when this
/// program is gone, however that came. An agent that ignores the polite signal
/// has a second. `0` is the guard's own group, never that of another program.
const GUARD: &str = r#"trap "" HUP INT TERM; read -r _; kill -TERM 0; sleep 1; kill -KILL 0"#;

/// The end of the guard's input that is held here. Empty, the group ends.
type Hold = Arc<Mutex<Option<ChildStdin>>>;

/// Its last error lines, which are written while they are read.
type Said = Arc<Mutex<VecDeque<String>>>;

/// A running process. Dropped, it is told to end.
pub struct Process {
    said: Said,
    hold: Hold,
    lines: Option<Sender<String>>,
}

/// The guard, at the head of a group of its own. That group is not the one
/// that has the terminal: the keys are for the screen, and an agent that reads
/// them there is stopped.
fn start_guard() -> std::io::Result<Child> {
    let mut shell = Command::new("/bin/sh");
    shell.args(["-c", GUARD, "dot-ai-guard"]).process_group(0);
    shell
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
}

fn let_go(hold: &Mutex<Option<ChildStdin>>) {
    drop(hold.lock().unwrap_or_else(PoisonError::into_inner).take());
}

impl Process {
    /// Starts `program` with `words` in `folder`, with `variables` besides its
    /// own; `tell` hears of each line and of the end, from another thread.
    ///
    /// # Errors
    ///
    /// What the system says when it cannot start.
    pub fn start(
        program: &str,
        words: &[String],
        folder: &str,
        variables: &[(&str, &str)],
        tell: impl Fn(Signal) + Send + 'static,
    ) -> std::io::Result<Self> {
        // The guard is there first: at no moment does an agent run without it.
        let mut guard = start_guard()?;
        let hold: Hold = Arc::new(Mutex::new(guard.stdin.take()));
        let group = i32::try_from(guard.id()).map_err(std::io::Error::other)?;
        let child = Command::new(program)
            .args(words)
            .current_dir(folder)
            .envs(variables.iter().copied())
            .env("DOT_AI_RAW", "1")
            .env("DOT_AGENT_NO_TMUX", "1")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .process_group(group)
            .spawn();
        let mut child = match child {
            Ok(child) => child,
            Err(error) => {
                let_go(&hold);
                thread::spawn(move || guard.wait());
                return Err(error);
            }
        };
        let (stdin, stdout, stderr) =
            (child.stdin.take(), child.stdout.take(), child.stderr.take());
        let lines = stdin.map(writer);
        let said = Said::default();
        let of_the_reader = Arc::clone(&said);
        let words = thread::spawn(move || {
            if let Some(from) = stderr {
                note_words(from, &of_the_reader);
            }
            words_of(&of_the_reader)
        });
        let of_the_waiter = Arc::clone(&hold);
        let status = thread::spawn(move || {
            let status = child.wait();
            // What the agent left behind ends with it, and with that its
            // output does.
            let_go(&of_the_waiter);
            let _ = guard.wait();
            status
        });
        thread::spawn(move || {
            let each = |from| each_line(from, LINE, |line| tell(Signal::Line(line)));
            stdout.into_iter().for_each(each);
            let said = words.join().unwrap_or_default();
            let status = status.join().unwrap_or(Err(ErrorKind::Other.into()));
            tell(Signal::Ended(how_it_ended(status, said)));
        });
        Ok(Self { said, hold, lines })
    }

    /// Writes `line` to it. To one that is gone, this does nothing: its end
    /// is told by [`Signal::Ended`].
    pub fn write(&self, line: &str) {
        if let Some(lines) = &self.lines {
            let _ = lines.send(format!("{line}\n"));
        }
    }

    /// The last it said on its error channel.
    #[must_use]
    pub fn said(&self) -> String {
        words_of(&self.said)
    }

    /// Closes its input: it has all it will get.
    pub fn finish_input(&mut self) {
        self.lines = None;
    }

    /// Ends it now, and all that it started.
    pub fn end(&self) {
        let_go(&self.hold);
    }
}

/// Writes each line that is sent to it, from a thread of its own.
fn writer(mut stdin: ChildStdin) -> Sender<String> {
    let (lines, to_write) = channel::<String>();
    thread::spawn(move || {
        for line in to_write {
            let written = stdin.write_all(line.as_bytes());
            if written.and_then(|()| stdin.flush()).is_err() {
                return;
            }
        }
    });
    lines
}

/// Why it ended, or `None` when all went well; `said` is its last words.
fn how_it_ended(status: std::io::Result<ExitStatus>, said: String) -> Option<String> {
    match status {
        Ok(status) if status.success() => None,
        Ok(status) if said.is_empty() => Some(format!("It ended with {status}.")),
        Ok(_) => Some(said),
        Err(error) => Some(error.to_string()),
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

/// Keeps the last lines of `from`, but for empty ones.
fn note_words(from: impl Read, said: &Said) {
    each_line(from, LINE, |line| {
        if line.trim().is_empty() {
            return;
        }
        let mut last = said.lock().unwrap_or_else(PoisonError::into_inner);
        if last.len() == LAST_WORDS {
            last.pop_front();
        }
        last.push_back(line);
    });
}

fn words_of(said: &Said) -> String {
    let last = said.lock().unwrap_or_else(PoisonError::into_inner);
    Vec::from(last.clone()).join("\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc::Receiver;
    use std::time::Duration;

    fn shell(script: &str) -> (Process, Receiver<Signal>) {
        let (to, from) = channel();
        let words = ["-c".to_owned(), script.to_owned()];
        let tell = move |signal| {
            let _ = to.send(signal);
        };
        (
            Process::start("sh", &words, "/", &[("GIVEN", "yes")], tell).unwrap(),
            from,
        )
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
    fn what_a_process_says_while_it_waits_is_known() {
        let (p, _from) = shell("echo 'open the page' >&2; exec sleep 60");
        for _ in 0..2000 {
            if p.said() == "open the page" {
                return;
            }
            thread::sleep(Duration::from_millis(10));
        }
        panic!("it said {:?}", p.said());
    }

    #[test]
    fn a_process_gets_the_variables_it_is_given() {
        let (_p, from) = shell("echo $GIVEN $DOT_AI_RAW");
        assert_eq!(next(&from), Signal::Line("yes 1".into()));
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
        assert!(Process::start("/no/such/program", &[], "/", &[], |_| ()).is_err());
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
        let (_p, from) = shell("ps -o pgid= -p $$; ps -o pgid= -p $PPID");
        assert_ne!(next(&from), next(&from));
    }

    /// Whether the process is there, and is no mere entry of one that was.
    fn is_alive(id: &str) -> bool {
        let words = ["-o", "stat=", "-p", id];
        let state = Command::new("ps").args(words).output().unwrap().stdout;
        let state = String::from_utf8(state).unwrap();
        !state.trim().is_empty() && !state.starts_with('Z')
    }

    fn line(from: &Receiver<Signal>) -> String {
        let signal = next(from);
        assert!(matches!(signal, Signal::Line(_)), "{signal:?}");
        let words = format!("{signal:?}");
        words[6..words.len() - 2].to_owned()
    }

    #[test]
    fn a_stubborn_agent_and_its_helpers_end_with_the_thread() {
        let script = "trap '' HUP INT TERM; sleep 60 & echo $!; echo $$; \
                      while :; do sleep 60; done";
        let (p, from) = shell(script);
        let ids = [line(&from), line(&from)];
        assert!(ids.iter().all(|id| is_alive(id)));
        drop(p);
        assert!(matches!(next(&from), Signal::Ended(Some(_))));
        for id in ids {
            assert!(!is_alive(&id));
        }
    }

    #[test]
    fn an_agent_that_reads_no_more_stops_only_the_writing() {
        let (p, from) = shell("exec <&-; echo shut; exec sleep 60");
        assert_eq!(line(&from), "shut");
        let lines = p.lines.clone().unwrap();
        let is_shut = (0..4000).any(|_| {
            thread::sleep(Duration::from_millis(5));
            lines.send("x\n".into()).is_err()
        });
        assert!(is_shut);
        p.write("nobody hears it");
    }

    #[test]
    fn an_end_says_why_in_the_best_words_there_are() {
        use std::os::unix::process::ExitStatusExt;
        let end = |code: i32, said: &str| {
            let status = ExitStatus::from_raw(code << 8);
            how_it_ended(Ok(status), said.to_owned())
        };
        assert_eq!(end(0, "said"), None);
        assert_eq!(end(3, "said").as_deref(), Some("said"));
        assert_eq!(end(3, "").unwrap(), "It ended with exit status: 3.");
        let lost = how_it_ended(Err(ErrorKind::Other.into()), "said".into());
        assert_eq!(lost.unwrap(), "other error");
    }

    #[test]
    fn what_an_agent_leaves_behind_ends_with_it() {
        let (_p, from) = shell("trap '' TERM; sleep 60 & echo $!");
        let id = line(&from);
        assert_eq!(next(&from), Signal::Ended(None));
        assert!(!is_alive(&id));
    }
}
