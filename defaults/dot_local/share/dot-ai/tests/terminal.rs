// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The program on a terminal of its own, made by `script`, which Linux and
//! macOS both have: no agent runs on once the screen is gone, however it went.

#![forbid(unsafe_code)]
#![warn(missing_docs)]
#![cfg(unix)]

use std::fs;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

/// An agent that ignores each signal it can, and the end of its input.
const STUBBORN: &str = r#"#!/bin/sh
# Stands for the dot of the dotfiles as well.
trap '' HUP INT TERM
sleep 90 &
echo "$!" > "$HOME/helper"
echo "$$" > "$HOME/agent.new"
mv "$HOME/agent.new" "$HOME/agent"
while :; do sleep 90; done
"#;

struct Window {
    /// All that the screen wrote.
    seen: Arc<Mutex<Vec<u8>>>,
    home: PathBuf,
    script: Child,
    keys: ChildStdin,
}

/// `start`, a line for the shell, on a terminal made by `script`.
fn on_a_terminal(start: &str, home: &Path) -> Command {
    let mut command = Command::new("script");
    if cfg!(target_os = "macos") {
        command.args(["-q", "/dev/null", "sh", "-c", start]);
    } else {
        command.args(["-qec", start, "/dev/null"]);
    }
    let path = format!("{}:/usr/bin:/bin", home.join("bin").display());
    command
        .env_clear()
        .env("HOME", home)
        .env("PATH", path)
        .env("PROGRAM", env!("CARGO_BIN_EXE_dot-ai"))
        .env("SHELL", "/bin/sh")
        .env("DOT_AI_TMUX", "0")
        .env("TERM", "xterm-256color")
        .current_dir(home);
    // cargo llvm-cov says there where the counts go.
    if let Ok(counts) = std::env::var("LLVM_PROFILE_FILE") {
        command.env("LLVM_PROFILE_FILE", counts);
    }
    command
}

impl Window {
    /// The screen in a new window, with a message sent to the agent.
    fn open(name: &str) -> Self {
        Self::open_with(name, r#"echo "$$" > "$HOME/screen"; exec "$PROGRAM""#)
    }

    /// The same, started by `start`, a line for the shell.
    fn open_with(name: &str, start: &str) -> Self {
        let home = std::env::temp_dir().join(format!("dot-ai-{name}-{}", std::process::id()));
        fs::create_dir_all(home.join("bin")).unwrap();
        for program in ["claude", "dot"] {
            let path = home.join("bin").join(program);
            // Another process writes it: what a second test starts meanwhile
            // would else have it open, and the system runs no such file.
            let write = r#"printf %s "$2" >"$1" && chmod 700 "$1""#;
            let mut shell = Command::new("/bin/sh");
            shell.args(["-c", write, "sh"]).arg(&path).arg(STUBBORN);
            assert!(shell.status().unwrap().success());
        }
        let mut script = on_a_terminal(start, &home)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .expect("`script` starts");
        let mut shown = script.stdout.take().unwrap();
        let (tell, is_open) = channel();
        let seen = Arc::new(Mutex::new(Vec::new()));
        let all = Arc::clone(&seen);
        thread::spawn(move || {
            let mut buffer = [0; 4096];
            while let Ok(n @ 1..) = shown.read(&mut buffer) {
                let mut picture = all.lock().unwrap();
                picture.extend_from_slice(&buffer[..n]);
                if String::from_utf8_lossy(&picture).contains("What should we build") {
                    let _ = tell.send(());
                }
            }
        });
        let mut window = Self {
            seen,
            keys: script.stdin.take().unwrap(),
            home,
            script,
        };
        // Before it is drawn, the terminal would change the keys.
        let patience = Duration::from_secs(20);
        is_open.recv_timeout(patience).expect("it is drawn");
        window.press(b"go\r");
        window
    }

    fn press(&mut self, keys: &[u8]) {
        self.keys.write_all(keys).unwrap();
        self.keys.flush().unwrap();
    }

    /// The process that wrote its number into the file `name`.
    fn id(&self, name: &str) -> String {
        let file = self.home.join(name);
        wait_for(name, || {
            fs::read_to_string(&file).is_ok_and(|t| t.ends_with('\n'))
        });
        fs::read_to_string(&file).unwrap().trim().to_owned()
    }
}

impl Drop for Window {
    fn drop(&mut self) {
        let _ = self.script.kill();
        let _ = self.script.wait();
        let _ = fs::remove_dir_all(&self.home);
    }
}

fn wait_for(what: &str, mut is_so: impl FnMut() -> bool) {
    let start = Instant::now();
    while !is_so() {
        assert!(start.elapsed() < Duration::from_secs(20), "{what}");
        thread::sleep(Duration::from_millis(20));
    }
}

fn is_alive(id: &str) -> bool {
    let words = ["-o", "stat=", "-p", id];
    let state = Command::new("ps").args(words).output().unwrap().stdout;
    let state = String::from_utf8(state).unwrap();
    !state.trim().is_empty() && !state.starts_with('Z')
}

/// Ends the screen in a way of its own, and waits until nothing is left.
fn nothing_is_left_after(name: &str, end: impl Fn(&mut Window)) {
    let mut window = Window::open(name);
    let ids = ["agent", "helper", "screen"].map(|part| window.id(part));
    assert!(ids.iter().all(|id| is_alive(id)), "{name}");
    end(&mut window);
    for (id, part) in ids.iter().zip(["the agent", "its helper", "the screen"]) {
        wait_for(&format!("{name}: {part} runs on"), || !is_alive(id));
    }
}

fn signal(window: &Window, name: &str) {
    let id = window.id("screen");
    let sent = Command::new("kill").args([name, &id]).status();
    assert!(sent.unwrap().success());
}

#[test]
fn no_agent_runs_on_after_the_person_left() {
    nothing_is_left_after("left", |window| window.press(b"\x03\x03"));
}

#[test]
fn a_screen_that_is_told_to_end_keeps_the_turn_as_stopped() {
    // What 0.2.582 left behind comes along.
    let start = r#"old="$HOME/.local/state/dot-ai/threads"; mkdir -p "$old"
        echo kept > "$old/kept.jsonl"; echo "$$" > "$HOME/screen"; exec "$PROGRAM""#;
    let mut window = Window::open_with("told", start);
    let screen = window.id("screen");
    window.id("agent");
    signal(&window, "-TERM");
    wait_for("the screen ends", || !is_alive(&screen));
    window.script.wait().unwrap();
    // The terminal was asked for light and dark, and is let go.
    let wrote = |what: &str| {
        let seen = window.seen.lock().unwrap();
        String::from_utf8_lossy(&seen).contains(what)
    };
    wait_for("the end", || wrote("\x1b[?2031h") && wrote("\x1b[?2031l"));
    let threads = window.home.join(".local/state/dot/ai/threads");
    let files = fs::read_dir(threads).unwrap().flatten();
    let logs = files.filter(|f| f.path().extension().is_some_and(|e| e == "jsonl"));
    let said: String = logs
        .map(|f| fs::read_to_string(f.path()).unwrap())
        .collect();
    assert!(said.contains(r#""text":"go""#), "{said}");
    assert!(said.contains(r#""text":"Stopped""#), "{said}");
    assert!(said.contains("kept"), "{said}");
}

#[test]
fn no_agent_runs_on_after_a_signal() {
    for name in ["-HUP", "-INT", "-TERM", "-KILL"] {
        nothing_is_left_after(name, |window| signal(window, name));
    }
}

#[test]
fn no_agent_runs_on_after_the_terminal_went_away() {
    nothing_is_left_after("closed", |window| window.script.kill().unwrap());
}

#[test]
fn a_screen_in_a_folder_that_is_gone_says_so() {
    let home = std::env::temp_dir().join(format!("dot-ai-gone-{}", std::process::id()));
    fs::create_dir_all(&home).unwrap();
    let start = r#"mkdir gone; cd gone; rmdir "$HOME/gone"; exec "$PROGRAM""#;
    let answer = on_a_terminal(start, &home).stdin(Stdio::null()).output();
    fs::remove_dir_all(&home).unwrap();
    let said = String::from_utf8(answer.unwrap().stdout).unwrap();
    assert!(said.contains("dot-ai: this folder is gone: "), "{said}");
}

/// The arguments that reach the tmux of a test, which is its home's own.
const OWN_TMUX: &str = r#"export DOT_AI_TMUX= TMUX_TMPDIR="$HOME"; "#;

fn has_tmux() -> bool {
    let found = Command::new("tmux").arg("-V").output();
    found.is_ok_and(|o| o.status.success())
}

/// Ends the tmux of a test, however the test ends.
struct OwnTmux(PathBuf);

impl OwnTmux {
    fn run(&self, words: &[&str]) -> String {
        let mut tmux = Command::new("tmux");
        tmux.args(["-L", "dot-ai"]).args(words);
        let done = tmux.env("TMUX_TMPDIR", &self.0).env_remove("TMUX").output();
        String::from_utf8(done.unwrap().stdout).unwrap()
    }
}

impl Drop for OwnTmux {
    fn drop(&mut self) {
        self.run(&["kill-server"]);
    }
}

#[test]
fn an_agent_goes_on_when_its_window_closes_and_another_window_shows_it() {
    if !has_tmux() {
        eprintln!("skipped: there is no tmux");
        return;
    }
    let start = format!(r#"{OWN_TMUX}exec "$PROGRAM""#);
    let mut window = Window::open_with("stays", &start);
    let tmux = OwnTmux(window.home.clone());
    let agent = window.id("agent");
    // The terminal is gone, as when SSH breaks off.
    window.script.kill().unwrap();
    window.script.wait().unwrap();
    wait_for("the window is gone", || {
        tmux.run(&["list-clients"]).is_empty()
    });
    assert!(is_alive(&agent), "the agent goes on");
    // A phone: small, and in another folder.
    let elsewhere = window.home.join("elsewhere");
    fs::create_dir(&elsewhere).unwrap();
    let start = format!(r#"stty cols 40 rows 15; {OWN_TMUX}exec "$PROGRAM" -r"#);
    let mut phone = on_a_terminal(&start, &window.home)
        .current_dir(&elsewhere)
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .spawn()
        .unwrap();
    wait_for("the list in the size of the phone", || {
        let shown = tmux.run(&["capture-pane", "-p", "-t", "dot-ai"]);
        shown.contains("Working") && shown.lines().all(|l| l.chars().count() <= 40)
    });
    // Leaving closes the window alone.
    phone.stdin.as_mut().unwrap().write_all(b"\x04").unwrap();
    wait_for("the phone has left", || phone.try_wait().unwrap().is_some());
    assert!(is_alive(&agent), "and the agent still goes on");
}

#[test]
fn what_was_typed_and_not_sent_is_there_when_the_window_closed() {
    if !has_tmux() {
        eprintln!("skipped: there is no tmux");
        return;
    }
    let start = format!(r#"stty cols 90 rows 20; {OWN_TMUX}exec "$PROGRAM""#);
    let mut window = Window::open_with("typed", &start);
    let tmux = OwnTmux(window.home.clone());
    window.id("agent");
    let shown = |text: &str| {
        let screen = tmux.run(&["capture-pane", "-p", "-t", "dot-ai"]);
        screen.contains(text)
    };
    window.press(b"half a thought");
    wait_for("it is typed", || shown("half a thought"));
    window.script.kill().unwrap();
    window.script.wait().unwrap();
    wait_for("the window is gone", || {
        tmux.run(&["list-clients"]).is_empty()
    });
    let mut again = on_a_terminal(&start, &window.home)
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .spawn()
        .unwrap();
    wait_for("a window shows it again", || {
        !tmux.run(&["list-clients"]).is_empty() && shown("half a thought")
    });
    again.kill().unwrap();
    again.wait().unwrap();
}

#[test]
fn a_screen_where_nobody_works_ends_with_its_tmux() {
    if !has_tmux() {
        eprintln!("skipped: there is no tmux");
        return;
    }
    let home = std::env::temp_dir().join(format!("dot-ai-rests-{}", std::process::id()));
    fs::create_dir_all(&home).unwrap();
    let tmux = OwnTmux(home.clone());
    let start = format!(r#"stty cols 90 rows 20; {OWN_TMUX}exec "$PROGRAM""#);
    let mut window = on_a_terminal(&start, &home)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    wait_for("the screen", || {
        let shown = tmux.run(&["capture-pane", "-p", "-t", "dot-ai"]);
        shown.contains("What should we build")
    });
    window.stdin.as_mut().unwrap().write_all(b"\x04").unwrap();
    let done = window.wait_with_output().unwrap();
    let said = String::from_utf8_lossy(&done.stdout);
    assert!(done.status.success() && !said.contains("go on"), "{said}");
    assert_eq!(tmux.run(&["list-sessions"]), "", "nothing stays");
    drop(tmux);
    fs::remove_dir_all(&home).unwrap();
}

#[test]
fn a_tmux_that_does_not_start_is_done_without() {
    let start = r#"printf '#!/bin/sh\nexit 1\n' >"$HOME/bin/tmux"; chmod +x "$HOME/bin/tmux"
echo "$$" > "$HOME/screen"; DOT_AI_TMUX= "$PROGRAM" 2>"$HOME/said""#;
    let window = Window::open_with("no-tmux", start);
    window.id("agent");
    let said = fs::read_to_string(window.home.join("said")).unwrap();
    assert!(said.contains("tmux did not start"), "{said}");
}
