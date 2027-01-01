// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The screen stays when its window closes: it runs in a tmux server of its
//! own, and each window, here or on a phone, shows that one screen.

use crate::environment::Environment;
use crate::watch::{Listener, Refusal};
use std::os::unix::net::UnixDatagram;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::Duration;

/// The name of the tmux server, and of its one session.
const NAME: &str = "dot-ai";

/// Tells the screen that it runs in that server.
const STAYS: &str = "DOT_AI_STAYS";

/// The server does nothing but to stay: no prefix key, no line on top, and all
/// that the terminal can do reaches the screen. The bar at the bottom is that of
/// the dotfiles, whose settings say so with `@dot_bar`; another is not shown. An option that an older tmux
/// does not know changes nothing.
const SETTINGS: [&[&str]; 16] = [
    &["if", "-F", "#{@dot_bar}", "", "set -g status off"],
    &["set", "-gq", "pane-border-status", "off"],
    // The screen asks the terminal itself for its colours.
    &["set", "-gq", "allow-passthrough", "on"],
    &["set", "-gq", "prefix", "None"],
    &["set", "-gq", "prefix2", "None"],
    &["set", "-gq", "mouse", "on"],
    &["set", "-gq", "default-terminal", "tmux-256color"],
    &["set", "-gq", "focus-events", "on"],
    &["set", "-gq", "set-clipboard", "on"],
    &["set", "-gq", "escape-time", "10"],
    &["set", "-gq", "extended-keys", "on"],
    // The window used last says how large the screen is.
    &["set", "-gq", "window-size", "latest"],
    &["set", "-gq", "set-titles", "on"],
    &["set", "-gq", "set-titles-string", "#T"],
    &["set", "-gq", "bell-action", "any"],
    &[
        "set",
        "-gq",
        "terminal-features",
        "*:RGB:extkeys:sync:clipboard:focus:title",
    ],
];

/// What a person wants to see who opens the screen.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Ask {
    /// A thread in the folder they are in.
    Here,
    /// The latest thread of that folder.
    Latest,
    /// The list of all threads.
    List,
    /// Whatever is shown.
    Any,
}

const WORDS: [(Ask, &str); 4] = [
    (Ask::Here, ""),
    (Ask::Latest, "-c"),
    (Ask::List, "-r"),
    (Ask::Any, "."),
];

impl Ask {
    /// The option of the command line that asks for it.
    #[must_use]
    pub fn word(self) -> &'static str {
        let is = |(ask, _): &&(Self, &str)| *ask == self;
        WORDS.iter().find(is).map_or("", |(_, word)| word)
    }

    fn of_word(word: &str) -> Option<Self> {
        let is = |(_, own): &&(Self, &str)| *own == word;
        WORDS.iter().find(is).map(|(ask, _)| *ask)
    }
}

/// Where the screen that stays is asked for something.
fn socket(environment: &Environment) -> PathBuf {
    crate::state::folder(environment).join("screen.sock")
}

/// Asks the screen that stays, if there is one, to show something.
#[must_use]
pub fn ask(environment: &Environment, ask: Ask, folder: &Path) -> bool {
    let text = format!("{}\t{}", ask.word(), folder.to_string_lossy());
    UnixDatagram::unbound()
        .and_then(|own| own.send_to(text.as_bytes(), socket(environment)))
        .is_ok()
}

/// Hears what is asked, for as long as the program runs.
///
/// # Errors
///
/// When another screen hears it, or the socket cannot be made.
pub fn hear(
    environment: &Environment,
    tell: impl Fn(Ask, PathBuf) + Send + 'static,
) -> Result<(), Refusal> {
    let listener = Listener::at(environment, socket(environment))?;
    std::thread::spawn(move || {
        let mut text = [0; 8192];
        while let Ok(length) = listener.receive(&mut text) {
            if let Some((ask, folder)) = read(&text[..length]) {
                tell(ask, folder);
            }
        }
    });
    Ok(())
}

fn read(text: &[u8]) -> Option<(Ask, PathBuf)> {
    let (word, folder) = std::str::from_utf8(text).ok()?.split_once('\t')?;
    let folder = PathBuf::from(folder);
    Some((Ask::of_word(word)?, folder)).filter(|(_, f)| f.is_absolute())
}

/// The tmux that the screen stays in: the one it runs in, or none.
#[must_use]
pub fn stays_in(environment: &Environment) -> Option<String> {
    environment.variable(STAYS).map(str::to_owned)
}

/// The command that shows the screen that stays, and starts it when there is
/// none: `program` with the option of `ask`, in `folder`. `None` where there
/// is no tmux, the person wants none (`DOT_AI_TMUX=0`), or this is that screen.
#[must_use]
pub fn window(
    environment: &Environment,
    program: &Path,
    ask: Ask,
    folder: &Path,
) -> Option<Command> {
    let is_wanted = environment.variable("DOT_AI_TMUX").unwrap_or("1") != "0";
    if !is_wanted || stays_in(environment).is_some() {
        return None;
    }
    let mut tmux = environment.program("tmux").ok()?;
    let own = tmux.get_program().to_string_lossy().into_owned();
    tmux.args(["-L", NAME, "-u", "start-server", ";"]);
    for setting in SETTINGS {
        tmux.args(setting).arg(";");
    }
    tmux.args(["new-session", "-A", "-s", NAME, "-n", NAME, "-c"])
        .arg(folder);
    tmux.arg("env").arg(format!("{STAYS}={own}")).arg(program);
    if !ask.word().is_empty() {
        tmux.arg(ask.word());
    }
    // tmux ends the line of commands at one that fails, as this does where
    // the table went with its last key: so it comes last.
    tmux.args([";", "unbind", "-aq", "-T", "root"]);
    // One in another tmux is as good as one in a terminal.
    tmux.env_remove("TMUX").env_remove("TMUX_PANE");
    Some(tmux)
}

/// Whether to paint in 24-bit colour without asking: in a tmux, which brings
/// the colours down for each window that cannot show them all. What it knows of
/// the window it has now is no answer: that may be none, or not the last.
#[must_use]
pub fn has_all_colours(environment: &Environment) -> bool {
    environment.variable("TMUX").is_some() && environment.variable("NO_COLOR").is_none()
}

/// Whether the screen runs on after the window was closed. A tmux that is
/// about to end still answers, so it is asked again.
#[must_use]
pub fn is_there(environment: &Environment) -> bool {
    let answers = || {
        let words = ["-L", NAME, "has-session", "-t", NAME];
        let done = environment
            .program("tmux")
            .map(|mut t| t.args(words).output());
        done.is_ok_and(|o| o.is_ok_and(|o| o.status.success()))
    };
    answers() && {
        std::thread::sleep(Duration::from_millis(100));
        answers()
    }
}

/// The command that closes the window and leaves the screen: `tmux` is the
/// one it runs in, whose socket is in `TMUX`.
#[must_use]
pub fn leave(tmux: &str) -> Command {
    let mut command = Command::new(tmux);
    command.arg("detach-client");
    command
}

#[cfg(test)]
mod tests;
