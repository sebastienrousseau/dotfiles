// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The entry point: everything is in the library.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use dot_ai::beonux;
use dot_ai::cli::{self, Next};
use dot_ai::environment::Environment;
use dot_ai::roster;
use dot_ai::screen::{FOLLOW_NO_MORE, Screen};
use dot_ai::state;
use dot_ai::stay::{self, Ask};
use dot_ai::store;
use dot_ai::world::world;
use petitcarnets as tea;
use std::io::{IsTerminal, Write};
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::time::{Duration, Instant};

fn main() -> ExitCode {
    let words = std::env::args_os()
        .skip(1)
        .map(|w| w.to_string_lossy().into_owned());
    let words: Vec<String> = words.collect();
    let environment = Environment::current();
    let answer = cli::run(&words, &environment, &mut std::io::stdout());
    let answer = answer.and_then(|next| match next {
        Next::Done => Ok(()),
        Next::OpenScreen(ask) => open_screen(&environment, ask),
    });
    answer.map_or_else(
        |why| {
            eprintln!("dot-ai-tui: {why}");
            ExitCode::FAILURE
        },
        |()| ExitCode::SUCCESS,
    )
}

/// What to do where no AI is ready: short lines, whole on a quarter of a
/// screen, and each command alone on its line, to be copied from.
const NO_AI: &str = "No AI is ready.

Turn on Beonux AI:
  beonux-assist setup

Or install an agent:
  dot ai install claude";

/// Shows the threads until the person leaves.
fn open_screen(environment: &Environment, ask: Ask) -> Result<(), String> {
    if !std::io::stdout().is_terminal() {
        return Err("the screen needs a terminal; `dot ai list` prints the agents".to_owned());
    }
    let folder = std::env::current_dir().map_err(|e| format!("this folder is gone: {e}"))?;
    state::bring_over(environment);
    if has_nothing_to_show(environment, &folder) {
        println!("{NO_AI}");
        return Ok(());
    }
    let program = std::env::current_exe().map_err(|e| format!("this program is gone: {e}"))?;
    // Who comes home, as over SSH, is given what is there.
    let is_home = environment.variable("HOME").map(Path::new) == Some(&folder);
    let wanted = if is_home && ask == Ask::Here {
        Ask::Any
    } else {
        ask
    };
    if let Some(mut window) = stay::window(environment, &program, ask, &folder) {
        let _ = stay::ask(environment, wanted, &folder);
        let start = Instant::now();
        let ended = window.status().is_ok_and(|s| s.success());
        if stay::is_there(environment) {
            println!("Your agents go on. `dot ai` shows them again.");
            return Ok(());
        }
        if ended || start.elapsed() > Duration::from_secs(2) {
            return Ok(());
        }
        eprintln!("dot-ai-tui: tmux did not start; agents end with this window");
    }
    show(environment, ask, folder)
}

/// Whether this is a Beonux where no AI was ever used: no agent is installed,
/// its own is off, and there is no thread to read.
fn has_nothing_to_show(environment: &Environment, folder: &Path) -> bool {
    let world = world(environment, folder.to_owned(), roster::TOOLS);
    let [only] = &*world.agents else {
        return false;
    };
    only.name == beonux::NAME && !beonux::is_on(environment) && world.store.heads().is_empty()
}

/// The screen itself.
fn show(environment: &Environment, ask: Ask, folder: PathBuf) -> Result<(), String> {
    store::keep_in(state::folder(environment).join("snapshots"));
    let mut screen = Screen::new(world(environment, folder.clone(), roster::TOOLS), "");
    screen.show_what_is_asked(ask, folder);
    if stay::stays_in(environment).is_some() {
        // Without it a second window shows the same all the same.
        let _ = stay::hear(environment, screen.ear());
    }
    let link = screen.link();
    let mut program = tea::Program::new(screen);
    if stay::has_all_colours(environment) {
        program = program.with_color_profile(tea::ColorProfile::TrueColor);
    }
    Screen::wake_with(&link, program.sender());
    let ended = program.run().map(drop).map_err(|e| e.to_string());
    print!("{FOLLOW_NO_MORE}");
    let _ = std::io::stdout().flush();
    ended
}
