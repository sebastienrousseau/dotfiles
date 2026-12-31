// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The program on a Beonux: with its own AI, and before that is turned on.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use std::fs;
use std::io::{BufRead, BufReader, Read, Write};
use std::os::unix::net::UnixListener;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

/// A home on a Beonux where no other AI is installed.
struct Home(PathBuf);

impl Home {
    fn new(name: &str) -> Self {
        // Short: the name of a socket has room for a hundred letters.
        let home = PathBuf::from(format!("/tmp/dot-ai-{name}-{}", std::process::id()));
        for folder in ["bin", "run/beonux-ai"] {
            fs::create_dir_all(home.join(folder)).unwrap();
        }
        let assist = home.join("bin/beonux-assist");
        let made = Command::new("/bin/sh")
            .args(["-c", r#"echo '#!/bin/sh' >"$1" && chmod 700 "$1""#, "sh"])
            .arg(assist)
            .status();
        assert!(made.unwrap().success());
        Self(home)
    }

    /// The program on a terminal, as it is started by hand.
    fn window(&self) -> Command {
        let (program, mut command) = (env!("CARGO_BIN_EXE_dot-ai-tui"), Command::new("script"));
        if cfg!(target_os = "macos") {
            command.args(["-q", "/dev/null", program]);
        } else {
            command.args(["-qec", program, "/dev/null"]);
        }
        let path = format!("{}:/usr/bin:/bin", self.0.join("bin").display());
        command.env_clear().env("HOME", &self.0).env("PATH", path);
        command
            .env("SHELL", "/bin/sh")
            .env("TERM", "xterm-256color");
        command.env("XDG_RUNTIME_DIR", self.0.join("run"));
        command.env("DOT_AI_TMUX", "0").current_dir(&self.0);
        // cargo llvm-cov says there where the counts go.
        if let Ok(counts) = std::env::var("LLVM_PROFILE_FILE") {
            command.env("LLVM_PROFILE_FILE", counts);
        }
        command
    }

    /// All that the threads hold.
    fn threads(&self) -> String {
        let folder = self.0.join(".local/state/dot/ai/threads");
        let files = fs::read_dir(folder).into_iter().flatten().flatten();
        files
            .filter_map(|f| fs::read_to_string(f.path()).ok())
            .collect()
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// A window that is closed at the end of its test.
struct Open(Child);

impl Drop for Open {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

/// Waits until a thread holds `what`.
fn wait_for(home: &Home, what: &str, picture: &Mutex<String>) {
    let start = Instant::now();
    while !home.threads().contains(what) {
        let (late, picture) = (start.elapsed() > Duration::from_secs(20), picture.lock());
        let threads = home.threads();
        assert!(
            !late,
            "no {what} in {threads:?}, and the window shows {picture:?}"
        );
        drop(picture);
        thread::sleep(Duration::from_millis(20));
    }
}

/// Answers what is asked at `socket`, until the test ends.
fn answer_at(socket: &Path) {
    let listener = UnixListener::bind(socket).unwrap();
    thread::spawn(move || {
        for stream in listener.incoming() {
            let mut stream = stream.unwrap();
            let (mut first, mut line) = (String::new(), String::new());
            let mut from = BufReader::new(stream.try_clone().unwrap());
            from.read_line(&mut first).unwrap();
            let mut length = 0;
            while from.read_line(&mut line).unwrap() > 0 && line != "\r\n" {
                if let Some(n) = line.strip_prefix("Content-Length: ") {
                    length = n.trim().parse().unwrap();
                }
                line.clear();
            }
            from.read_exact(&mut vec![0; length]).unwrap();
            let body = if first.starts_with("GET /props ") {
                "{\"default_generation_settings\":{\"n_ctx\":4096}}\n"
            } else {
                "data: {\"choices\":[{\"delta\":{\"content\":\"Ahoy.\"}}]}\n"
            };
            write!(stream, "HTTP/1.1 200 OK\r\n\r\n{body}").unwrap();
        }
    });
}

#[test]
fn beonux_answers_on_the_screen() {
    let home = Home::new("ours");
    answer_at(&home.0.join("run/beonux-ai/model.sock"));
    let mut window = home.window();
    let window = window.stdin(Stdio::piped()).stdout(Stdio::piped()).spawn();
    let mut window = Open(window.expect("`script` starts"));
    let mut shown = window.0.stdout.take().unwrap();
    let (mut buffer, mut picture) = ([0; 4096], String::new());
    while !picture.contains("What should we build") {
        let n = shown.read(&mut buffer).unwrap();
        assert!(n > 0, "{picture}");
        picture.push_str(&String::from_utf8_lossy(&buffer[..n]));
    }
    let later = Arc::new(Mutex::new(String::new()));
    let of_the_reader = Arc::clone(&later);
    thread::spawn(move || {
        while let Ok(n @ 1..) = shown.read(&mut buffer) {
            let more = String::from_utf8_lossy(&buffer[..n]);
            of_the_reader.lock().unwrap().push_str(&more);
        }
    });
    let mut keys = window.0.stdin.take().unwrap();
    keys.write_all(b"hello\r").unwrap();
    keys.flush().unwrap();
    wait_for(&home, r#"{"is":"agent","text":"Ahoy."}"#, &later);
}

#[test]
fn a_beonux_without_an_ai_says_how_to_get_one() {
    let home = Home::new("none");
    let answer = home.window().stdin(Stdio::null()).output().unwrap();
    let said = String::from_utf8(answer.stdout).unwrap();
    assert!(answer.status.success(), "{said}");
    let lines: Vec<&str> = said.lines().map(str::trim).collect();
    // Each command has a line of its own, to be copied from.
    assert!(lines.contains(&"beonux-assist setup"), "{said}");
    assert!(lines.contains(&"dot ai install claude"), "{said}");
    // A quarter of a small screen shows 32 letters in a line.
    assert!(lines.iter().all(|l| l.chars().count() <= 30), "{said}");
}
