// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The entry point: everything is in the library.

use dot_ai::screen::Screen;
use dot_ai::world::world;
use petitcarnets as tea;
use std::process::ExitCode;

const ROSTER: [(&str, &str, &str); 5] = [
    ("claude", "claude", "Claude Code"),
    ("codex", "codex", "Codex CLI"),
    ("goose", "goose", "Goose"),
    ("opencode", "opencode", "OpenCode"),
    ("aider", "aider", "Aider"),
];

fn main() -> ExitCode {
    let folder = std::env::current_dir().unwrap_or_default();
    let screen = Screen::new(world(|n| std::env::var_os(n), folder, &ROSTER), "");
    let link = screen.link();
    let program = tea::Program::new(screen);
    Screen::wake_with(&link, program.sender());
    match program.run() {
        Ok(_) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("dot-ai-tui: {error}");
            ExitCode::FAILURE
        }
    }
}
