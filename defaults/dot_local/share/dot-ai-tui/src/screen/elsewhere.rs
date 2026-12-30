// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Claude Code's commands that `dot ai` does not have: each says what to do
//! instead, so that none is taken for a message by an AI that does not know
//! it.

use super::Screen;

const ELSEWHERE: [(&[&str], &str); 14] = [
    (
        &["add-dir"],
        "An agent works in one project. Open the other with cd and dot ai: both stay in your list.",
    ),
    (
        &["effort", "fast"],
        "Choose it with the model: /model. What only this AI has is in /open.",
    ),
    (
        &["theme", "color", "tui"],
        "dot theme set changes the colours everywhere, here too.",
    ),
    (&["vim"], "/editor writes the message in your own editor."),
    (
        &["sandbox"],
        "Every agent is in dot's sandbox. dot ai policy show says what it may do.",
    ),
    (
        &["ide", "desktop", "app"],
        "dot ai stays in the terminal. /diff and /editor open what you changed.",
    ),
    (
        &["keybindings"],
        "The keys are the same for every AI: ? shows them.",
    ),
    (
        &["statusline", "terminal-setup", "focus"],
        "There is nothing to set up. /panel and /sidebar show or hide the sides.",
    ),
    (
        &["remote-control", "rc", "mobile"],
        "Not in dot ai yet. The AI's own screen may have it: /open.",
    ),
    (
        &["teleport", "remote-env", "web-setup"],
        "Threads stay on this computer; /resume shows them all.",
    ),
    (
        &["schedule", "loop"],
        "dot system schedule list shows what runs by itself. /limit stops an agent in time.",
    ),
    (
        &["pr-comments", "autofix-pr"],
        "Ask the agent to read them with gh, and /pr opens a pull request.",
    ),
    (
        &["release-notes"],
        "dot version says what you have; the CHANGELOG says what is new.",
    ),
    (
        &["voice"],
        "Use the dictation of your computer or phone: it writes into the box.",
    ),
];

impl Screen {
    /// Whether `text` is a command that is done elsewhere; then it says how.
    pub(super) fn is_elsewhere(&mut self, text: &str) -> bool {
        let text = text.trim();
        if text.starts_with('!') {
            "Nothing is run from here. Ask the agent to run it, or use another window."
                .clone_into(&mut self.notice);
            return true;
        }
        let Some(name) = text.strip_prefix('/') else {
            return false;
        };
        let name = name.split_whitespace().next().unwrap_or_default();
        let says_so = |c: &crate::provider::Own| c.name == name;
        if self.talk().commands.iter().any(says_so) {
            return false;
        }
        let found = ELSEWHERE.iter().find(|(names, _)| names.contains(&name));
        if let Some((_, how)) = found {
            (*how).clone_into(&mut self.notice);
        }
        found.is_some()
    }
}
