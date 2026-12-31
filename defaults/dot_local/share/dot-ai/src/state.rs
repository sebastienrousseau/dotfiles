// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Where `dot ai` keeps its threads, its snapshots and its socket:
//! `$XDG_STATE_HOME/dot/ai`. Up to 0.2.582 they were in
//! `$XDG_STATE_HOME/dot-ai`; what is there comes along, and nothing is
//! deleted or written over.

use crate::environment::Environment;
use std::fs;
use std::os::unix::fs::{DirBuilderExt, symlink};
use std::path::{Path, PathBuf};

/// The folder up to 0.2.582, and what the program had in it.
const OLD: &str = "dot-ai";
const THREADS: &str = "threads";

/// The folder. It is the old one for as long as the threads are only there,
/// so that no thread is ever out of sight.
#[must_use]
pub fn folder(environment: &Environment) -> PathBuf {
    let (old, new) = both(environment);
    if is_folder(&old.join(THREADS)) && !new.join(THREADS).exists() {
        old
    } else {
        new
    }
}

/// Brings what is in the old folder to the new one, and leaves a link there:
/// a screen of the version before, which may still run, goes on with it, and
/// so does that version when somebody goes back to it.
pub fn bring_over(environment: &Environment) {
    let (old, new) = both(environment);
    if !is_folder(&old) {
        return;
    }
    let made = fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&new);
    if made.is_err() {
        return;
    }
    move_into(&old, &new);
    // Only an empty folder goes: what could not be moved stays where it is.
    if fs::remove_dir(&old).is_ok() {
        let _ = symlink("dot/ai", &old);
    }
}

fn both(environment: &Environment) -> (PathBuf, PathBuf) {
    let in_home =
        || Path::new(environment.variable("HOME").unwrap_or_default()).join(".local/state");
    // As the specification says, a path that is not absolute does not count.
    let state = environment
        .variable("XDG_STATE_HOME")
        .map(PathBuf::from)
        .filter(|path| path.is_absolute())
        .unwrap_or_else(in_home);
    (state.join(OLD), state.join("dot/ai"))
}

/// A folder, and no link to one.
fn is_folder(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|kind| kind.is_dir())
}

/// Moves each entry of `from` to `to`. Where both have a folder of one name,
/// their entries are put together; a file that is there already stays.
fn move_into(from: &Path, to: &Path) {
    for entry in fs::read_dir(from).into_iter().flatten().flatten() {
        let (old, new) = (entry.path(), to.join(entry.file_name()));
        if fs::symlink_metadata(&new).is_err() {
            let _ = fs::rename(&old, &new);
        } else if is_folder(&old) && is_folder(&new) {
            move_into(&old, &new);
            let _ = fs::remove_dir(&old);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;

    fn environment(state: &Folder) -> Environment {
        let state = state.path.to_str().unwrap();
        Environment::fixed(&[("XDG_STATE_HOME", state)], "box", std::time::UNIX_EPOCH)
    }

    fn read(folder: &Folder, name: &str) -> String {
        fs::read_to_string(folder.path.join(name)).unwrap_or_default()
    }

    #[test]
    fn a_new_home_has_only_the_new_folder() {
        let state = Folder::new();
        bring_over(&environment(&state));
        assert_eq!(folder(&environment(&state)), state.path.join("dot/ai"));
        assert!(!state.path.join("dot-ai").exists());
    }

    #[test]
    fn a_path_that_is_not_absolute_does_not_count() {
        let names = [("HOME", "/home/a"), ("XDG_STATE_HOME", "not/absolute")];
        let environment = Environment::fixed(&names, "box", std::time::UNIX_EPOCH);
        let expected = Path::new("/home/a/.local/state/dot/ai");
        assert_eq!(folder(&environment), expected);
    }

    #[test]
    fn the_threads_come_along_and_the_old_path_still_leads_to_them() {
        let state = Folder::new();
        state.write("dot-ai/threads/a.json", "a");
        state.write("dot-ai/snapshots/p/HEAD", "p");
        state.write("dot/ai/watch.log", "w");
        assert_eq!(folder(&environment(&state)), state.path.join("dot-ai"));
        for _ in 0..2 {
            bring_over(&environment(&state));
            assert_eq!(folder(&environment(&state)), state.path.join("dot/ai"));
            assert_eq!(read(&state, "dot/ai/threads/a.json"), "a");
            assert_eq!(read(&state, "dot/ai/snapshots/p/HEAD"), "p");
            assert_eq!(read(&state, "dot/ai/watch.log"), "w");
            assert_eq!(read(&state, "dot-ai/threads/a.json"), "a", "by the link");
        }
    }

    #[test]
    fn nothing_is_written_over() {
        let state = Folder::new();
        state.write("dot-ai/threads/a.json", "old");
        state.write("dot-ai/threads/b.json", "b");
        state.write("dot/ai/threads/a.json", "new");
        bring_over(&environment(&state));
        assert_eq!(read(&state, "dot/ai/threads/a.json"), "new");
        assert_eq!(read(&state, "dot/ai/threads/b.json"), "b");
        assert_eq!(read(&state, "dot-ai/threads/a.json"), "old", "it stays");
        assert_eq!(folder(&environment(&state)), state.path.join("dot/ai"));
    }

    #[test]
    fn where_nothing_can_be_moved_the_old_folder_is_used() {
        let state = Folder::new();
        state.write("dot-ai/threads/a.json", "a");
        // A file is where the folder should be.
        state.write("dot", "");
        bring_over(&environment(&state));
        assert_eq!(folder(&environment(&state)), state.path.join("dot-ai"));
        assert_eq!(read(&state, "dot-ai/threads/a.json"), "a");
    }
}
