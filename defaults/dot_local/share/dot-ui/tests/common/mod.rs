// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The built program on a pseudo-terminal, made by `script`, which Linux and
//! macOS both have.

use std::io::{Read as _, Write as _};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{self, Receiver};
use std::thread;
use std::time::{Duration, Instant};

/// How long anything may take before a test fails.
const PATIENCE: Duration = Duration::from_secs(20);

/// A shell script that runs on a terminal of its own. `dot-ui` is on its PATH.
pub struct OnTerminal {
    script: Child,
    keys: ChildStdin,
    output: Receiver<Vec<u8>>,
    /// Everything the terminal was sent so far.
    pub screen: String,
}

impl OnTerminal {
    /// Starts `script` with these variables and no others that change colours.
    pub fn start(script: &str, variables: &[(&str, &str)]) -> Self {
        // A test that runs in the background of a shell ignores ctrl+c, and so
        // would all that it starts.
        let heeds_ctrl_c = "$SIG{INT} = 'DEFAULT'; exec @ARGV or die";
        let mut command = Command::new("perl");
        command.args(["-e", heeds_ctrl_c, "script"]);
        if cfg!(target_os = "macos") {
            command.args(["-q", "/dev/null", "sh", "-c", script]);
        } else {
            command.args(["-qec", script, "/dev/null"]);
        }
        let program = std::path::Path::new(env!("CARGO_BIN_EXE_dot-ui"));
        let path = std::env::var("PATH").unwrap_or_default();
        let folder = program.parent().expect("a folder").display();
        for name in ["CI", "NO_COLOR", "CLICOLOR", "CLICOLOR_FORCE", "COLORTERM"] {
            command.env_remove(name);
        }
        let mut script = command
            .env("PATH", format!("{folder}:{path}"))
            .env("SHELL", "/bin/sh")
            .env("TERM", "tmux-256color")
            .envs(variables.iter().copied())
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .expect("`script` starts");
        let mut stdout = script.stdout.take().expect("its output");
        let (sender, output) = mpsc::channel();
        thread::spawn(move || {
            let mut buffer = [0; 4096];
            while let Ok(n @ 1..) = stdout.read(&mut buffer) {
                if sender.send(buffer[..n].to_vec()).is_err() {
                    return;
                }
            }
        });
        Self {
            keys: script.stdin.take().expect("its input"),
            script,
            output,
            screen: String::new(),
        }
    }

    /// Waits until `text` was written, then sends `keys`.
    pub fn answer(&mut self, text: &str, keys: &str) {
        self.wait_for(text);
        self.keys.write_all(keys.as_bytes()).expect("it reads keys");
        self.keys.flush().expect("it reads keys");
    }

    /// Waits until `text` was written.
    pub fn wait_for(&mut self, text: &str) {
        let end = Instant::now() + PATIENCE;
        let mut bytes = std::mem::take(&mut self.screen).into_bytes();
        loop {
            self.screen = String::from_utf8_lossy(&bytes).into_owned();
            if self.screen.contains(text) {
                return;
            }
            let left = end.saturating_duration_since(Instant::now());
            let Ok(more) = self.output.recv_timeout(left) else {
                panic!("no {text:?} in {:?}", self.screen);
            };
            bytes.extend(more);
        }
    }
}

impl Drop for OnTerminal {
    fn drop(&mut self) {
        // The scripts end by themselves; one that hangs must not stay.
        let _ = self.script.kill();
        let _ = self.script.wait();
    }
}
