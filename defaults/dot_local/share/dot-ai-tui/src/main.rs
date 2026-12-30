// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The entry point: everything is in the library.

use dot_ai::cli::{self, Next};
use dot_ai::environment::Environment;
use dot_ai::roster;
use dot_ai::screen::Screen;
use dot_ai::world::world;
use petitcarnets as tea;
use std::io::IsTerminal;
use std::process::ExitCode;

fn main() -> ExitCode {
    let words = std::env::args_os()
        .skip(1)
        .map(|w| w.to_string_lossy().into_owned());
    let words: Vec<String> = words.collect();
    let environment = Environment::current();
    let answer = cli::run(&words, &environment, &mut std::io::stdout());
    let answer = answer.and_then(|next| match next {
        Next::Done => Ok(()),
        Next::OpenScreen => open_screen(&environment),
    });
    answer.map_or_else(
        |why| {
            eprintln!("dot-ai-tui: {why}");
            ExitCode::FAILURE
        },
        |()| ExitCode::SUCCESS,
    )
}

/// Shows the threads until the person leaves.
fn open_screen(environment: &Environment) -> Result<(), String> {
    if !std::io::stdout().is_terminal() {
        return Err("the screen needs a terminal; `dot ai list` prints the agents".to_owned());
    }
    let folder = std::env::current_dir().map_err(|e| format!("this folder is gone: {e}"))?;
    let screen = Screen::new(world(environment, folder, roster::TOOLS), "");
    let link = screen.link();
    let program = tea::Program::new(screen);
    Screen::wake_with(&link, program.sender());
    program.run().map(drop).map_err(|e| e.to_string())
}
