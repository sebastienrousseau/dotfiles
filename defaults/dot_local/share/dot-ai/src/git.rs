// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Runs git, outside of the sandbox that the agents work in. So it is never
//! told of a repository's own settings: [`crate::store`] and
//! [`crate::view`] have what it is told of instead.

use std::ffi::OsStr;
use std::io::Write;
use std::path::Path;
use std::process::{Command, Output, Stdio};

/// What holds whatever the person's own settings say: no program of a hook or
/// a watcher, and each file as it is.
const SETTINGS: [&str; 8] = [
    "core.fsmonitor=",
    "core.hooksPath=/dev/null",
    "core.symlinks=true",
    "core.fileMode=true",
    "core.splitIndex=false",
    "core.sharedRepository=umask",
    "submodule.recurse=false",
    "diff.submodule=short",
];

/// What git takes from the person's environment. The rest, such as `GIT_DIR`,
/// would lead it to another repository.
const KEPT: [&str; 4] = [
    "GIT_CONFIG_GLOBAL",
    "GIT_CONFIG_SYSTEM",
    "GIT_CONFIG_NOSYSTEM",
    "GIT_EXEC_PATH",
];

/// Whether git is told `name` of the person's environment.
pub(crate) fn is_kept(name: &OsStr) -> bool {
    let name = name.to_string_lossy();
    !name.starts_with("GIT_") || KEPT.contains(&name.as_ref())
}

/// Git in `folder`, with what it creates `private` to the person or not.
pub(crate) fn command(folder: &Path, private: bool) -> Command {
    let mut command = if private {
        let mut shell = Command::new("/bin/sh");
        shell.args(["-c", r#"umask 077; exec git "$@""#, "git"]);
        shell
    } else {
        Command::new("git")
    };
    for (name, _) in std::env::vars_os().filter(|(name, _)| !is_kept(name)) {
        command.env_remove(name);
    }
    for setting in SETTINGS {
        command.args(["-c", setting]);
    }
    command
        .current_dir(folder)
        .stdin(Stdio::null())
        .env("GIT_OPTIONAL_LOCKS", "0")
        // An object that is missing is not fetched.
        .env("GIT_NO_LAZY_FETCH", "1")
        .env("GIT_ALLOW_PROTOCOL", "none");
    command
}

/// What it prints, or the last line of its complaint.
pub(crate) fn answer(command: &mut Command) -> Result<Vec<u8>, String> {
    fed(command, "")
}

/// The same, for a command that reads `text`.
pub(crate) fn fed(command: &mut Command, text: &str) -> Result<Vec<u8>, String> {
    let output = run(command, text).map_err(|error| error.to_string())?;
    if output.status.success() {
        return Ok(output.stdout);
    }
    let said = String::from_utf8_lossy(&output.stderr);
    Err(said.lines().last().unwrap_or("git failed").to_owned())
}

/// Runs it, and gives it `text` meanwhile: it may answer before it has read
/// all of it.
fn run(command: &mut Command, text: &str) -> std::io::Result<Output> {
    if text.is_empty() {
        return command.output();
    }
    command.stdin(Stdio::piped());
    let mut child = command
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()?;
    let stdin = child.stdin.take();
    std::thread::scope(|scope| {
        // One that fails says why itself.
        scope.spawn(|| stdin.map(|mut to| to.write_all(text.as_bytes())));
        child.wait_with_output()
    })
}

/// The names in a list that git made with `-z`. One that is no UTF-8 is left
/// out: nothing here can name it, so nothing touches it.
pub(crate) fn names(list: &[u8]) -> Vec<String> {
    let names = list.split(|byte| *byte == 0);
    let names = names.filter_map(|name| std::str::from_utf8(name).ok());
    names
        .filter(|name| !name.is_empty())
        .map(str::to_owned)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_git_that_is_not_there_says_so() {
        assert!(answer(&mut Command::new("/no/such/git")).is_err());
    }

    #[test]
    fn a_name_that_is_no_text_is_left_out() {
        assert_eq!(names(b"a\0x\xff\0\0b\r\0"), ["a", "b\r"]);
    }
}
