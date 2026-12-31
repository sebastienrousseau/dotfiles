// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The program itself: its status, its messages, and what a signal leaves.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use std::fs;
use std::io::{BufRead, BufReader};
use std::os::unix::process::ExitStatusExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, ExitStatus, Output, Stdio};
use std::time::{Duration, Instant};

/// A folder of its own for each test, gone at the end.
struct Home(PathBuf);

impl Home {
    fn new(name: &str) -> Self {
        let path = std::env::temp_dir().join(format!("dot-ai-{name}-{}", std::process::id()));
        fs::create_dir_all(&path).unwrap();
        Self(path)
    }

    /// The program, in a world with this home and nothing else.
    fn program(&self, words: &[&str]) -> Command {
        self.started_by(Command::new(env!("CARGO_BIN_EXE_dot-ai-tui")), words)
    }

    /// The same, started by another program.
    fn started_by(&self, mut program: Command, words: &[&str]) -> Command {
        program
            .args(words)
            .env_clear()
            .env("HOME", &self.0)
            .env("PATH", "/usr/bin:/bin");
        program.env("XDG_RUNTIME_DIR", &self.0).env("TZ", "UTC");
        // cargo llvm-cov says there where the counts go.
        if let Ok(counts) = std::env::var("LLVM_PROFILE_FILE") {
            program.env("LLVM_PROFILE_FILE", counts);
        }
        program
    }

    fn answer(&self, words: &[&str]) -> (Option<i32>, String, String) {
        let Output {
            status,
            stdout,
            stderr,
        } = self.program(words).output().unwrap();
        let text = |bytes| String::from_utf8(bytes).unwrap();
        (status.code(), text(stdout), text(stderr))
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

#[test]
fn a_command_that_ends_well_has_status_0_and_one_that_fails_1() {
    let home = Home::new("status");
    let (status, out, err) = home.answer(&["--version"]);
    assert_eq!((status, err.as_str()), (Some(0), ""));
    assert!(out.starts_with("dot-ai-tui "));
    let none = "No agent usage in the last 30 days.\n".to_owned();
    assert_eq!(home.answer(&["cost"]), (Some(0), none, String::new()));
    let (status, out, err) = home.answer(&["cost", "--by"]);
    assert_eq!((status, out.as_str()), (Some(1), ""));
    assert!(
        err.starts_with("dot-ai-tui: usage: dot ai cost show "),
        "{err}"
    );
}

#[test]
fn an_event_is_added_to_the_run_log() {
    let home = Home::new("event");
    let event = [
        "--log-event",
        "vibe",
        "it's; DROP TABLE runs",
        "3",
        "1.5",
        "0.2",
        "2026-11-09T10:00:00Z",
    ];
    assert_eq!(home.answer(&event), (Some(0), String::new(), String::new()));
    let mut sqlite = Command::new("sqlite3");
    sqlite
        .args(["-batch", "-init", "/dev/null"])
        .arg(home.0.join(".local/share/dotfiles-ai.db"));
    let rows = sqlite
        .arg("SELECT delegate, project, exit_code FROM runs")
        .output()
        .unwrap();
    assert_eq!(
        String::from_utf8(rows.stdout).unwrap(),
        "vibe|it's; DROP TABLE runs|3\n"
    );
}

/// Starts a watch and waits for its first line.
fn watch(home: &Home) -> (Child, PathBuf) {
    // A test that runs in the background of a shell ignores the interrupt, and
    // so would all that it starts.
    let mut heeds_it = Command::new("perl");
    heeds_it.args(["-e", "$SIG{INT} = 'DEFAULT'; exec @ARGV or die"]);
    let mut watch = home
        .started_by(heeds_it, &[env!("CARGO_BIN_EXE_dot-ai-tui"), "watch"])
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let mut line = String::new();
    BufReader::new(watch.stdout.take().unwrap())
        .read_line(&mut line)
        .unwrap();
    let socket = home.0.join("dot/agent-events.sock");
    let want = format!(
        "dot ai status --watch: 0 session(s), listening on {}\n",
        socket.display()
    );
    assert_eq!(line, want);
    (watch, socket)
}

/// How it ended; one that goes on is stopped, and fails the test.
fn end_of(watch: &mut Child) -> ExitStatus {
    let start = Instant::now();
    loop {
        if let Some(status) = watch.try_wait().unwrap() {
            return status;
        }
        if start.elapsed() > Duration::from_secs(20) {
            watch.kill().unwrap();
            watch.wait().unwrap();
            panic!("the watch goes on");
        }
        std::thread::sleep(Duration::from_millis(5));
    }
}

fn wait_until_gone(path: &Path) {
    let start = Instant::now();
    while path.exists() {
        assert!(
            start.elapsed() < Duration::from_secs(20),
            "the socket stays"
        );
        std::thread::sleep(Duration::from_millis(5));
    }
}

#[test]
fn the_socket_goes_however_the_watch_ends() {
    let home = Home::new("signal");
    for signal in ["INT", "TERM", "HUP", "KILL"] {
        let (mut watch, socket) = watch(&home);
        assert!(socket.exists());
        let sent = Command::new("kill")
            .args(["-s", signal, &watch.id().to_string()])
            .status();
        assert!(sent.unwrap().success());
        assert!(end_of(&mut watch).signal().is_some(), "{signal} ends it");
        wait_until_gone(&socket);
    }
}

#[test]
fn a_second_watch_leaves_the_first_alone() {
    let home = Home::new("second");
    let (mut first, socket) = watch(&home);
    let (status, out, _) = home.answer(&["watch"]);
    let want = format!(
        "dot ai status --watch: already running on {}\n",
        socket.display()
    );
    assert_eq!((status, out), (Some(0), want));
    assert!(socket.exists());
    first.kill().unwrap();
    first.wait().unwrap();
    wait_until_gone(&socket);
}

#[test]
fn the_screen_says_that_it_needs_a_terminal() {
    let (status, out, err) = Home::new("screen").answer(&[]);
    assert_eq!((status, out.as_str()), (Some(1), ""));
    assert_eq!(
        err,
        "dot-ai-tui: the screen needs a terminal; `dot ai list` prints the agents\n"
    );
}
