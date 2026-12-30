// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use crate::test_folder::Folder;
use std::os::unix::fs::{PermissionsExt, symlink};
use std::process::Command;

/// A repository with some files, and the turns done in it.
struct Work {
    folder: Folder,
    turns: Vec<(String, String)>,
}

impl Work {
    fn new() -> Self {
        let folder = Folder::new();
        let mut git = Command::new("git");
        let git = git.args(["init", "-q"]).arg(&folder.path).status();
        assert!(git.unwrap().success());
        for (name, text) in [
            ("edited.txt", "one\ntwo\n"),
            ("gone.txt", "still here\n"),
            ("run.sh", "#!/bin/sh\n"),
            ("deep/er/old name.txt", "moved\n"),
            (".gitignore", "secret\n"),
            ("secret", "ignored\n"),
        ] {
            folder.write(name, text);
        }
        symlink("edited.txt", folder.at("link")).unwrap();
        let turns = Vec::new();
        Self { folder, turns }
    }

    fn sh(&self, script: &str) {
        let mut sh = Command::new("sh");
        let done = sh.args(["-ec", script]).current_dir(&self.folder.path);
        assert!(done.status().unwrap().success(), "{script}");
    }

    fn tree(&self) -> String {
        snapshot(&self.folder.path).unwrap()
    }

    /// A turn in which the agent runs `script`.
    fn turn(&mut self, script: &str) {
        let before = self.tree();
        self.sh(script);
        self.turns.push((before, self.tree()));
    }

    fn undo(&self) -> Undone {
        undo(&self.folder.path, &self.turns).unwrap()
    }

    fn read(&self, name: &str) -> String {
        fs::read_to_string(self.folder.at(name)).unwrap_or_default()
    }
}

const EVERYTHING: &str = "echo three >>edited.txt; rm gone.txt; chmod +x run.sh
    mv 'deep/er/old name.txt' 'deep/new.txt'; ln -sf run.sh link
    mkdir -p made/up; echo new >made/up/file; printf 'a\\0b' >made/binary";

#[test]
fn every_file_is_as_it_was_whatever_changed_it() {
    let mut work = Work::new();
    let start = work.tree();
    work.turn(EVERYTHING);
    work.turn("echo four >>edited.txt; rm -r made; mkdir gone.txt; echo x >gone.txt/x");
    let done = work.undo();
    assert_eq!(work.tree(), start, "to the byte, the mode and the link");
    assert_eq!(done.trees.1, start);
    assert_eq!((done.kept, done.failed), (Vec::new(), None));
    assert!(!work.folder.at("made").exists(), "no empty folder is left");
    let mode = fs::metadata(work.folder.at("run.sh"))
        .unwrap()
        .permissions();
    assert_eq!(mode.mode() & 0o111, 0);
    assert_eq!(work.read("secret"), "ignored\n");
}

#[test]
fn the_undoing_can_be_undone() {
    let mut work = Work::new();
    work.turn(EVERYTHING);
    let end = work.tree();
    let done = work.undo();
    let again = undo(&work.folder.path, &[done.trees]).unwrap();
    assert_eq!((work.tree(), again.trees.1), (end.clone(), end));
}

#[test]
fn what_the_person_changed_since_is_left_alone() {
    let mut work = Work::new();
    work.turn("echo agent >>edited.txt; echo agent >made.txt; rm gone.txt");
    work.sh("echo person >>edited.txt; echo person >own.txt");
    let done = work.undo();
    assert_eq!(done.kept, ["edited.txt"]);
    assert_eq!(work.read("edited.txt"), "one\ntwo\nagent\nperson\n");
    assert_eq!(work.read("own.txt"), "person\n", "no turn touched it");
    assert!(!work.folder.at("made.txt").exists());
    assert_eq!(work.read("gone.txt"), "still here\n");
}

#[test]
fn what_the_person_changed_between_two_turns_is_left_alone() {
    let mut work = Work::new();
    work.turn("echo agent >>edited.txt; echo agent >>run.sh");
    work.sh("echo person >>edited.txt");
    work.turn("echo again >>edited.txt; echo again >>run.sh");
    let done = work.undo();
    assert_eq!(done.kept, ["edited.txt"]);
    assert_eq!(work.read("run.sh"), "#!/bin/sh\n");
}

#[test]
fn the_index_of_the_person_is_not_touched() {
    let mut work = Work::new();
    work.sh("git add edited.txt");
    let staged = fs::read(work.folder.at(".git/index")).unwrap();
    work.turn(EVERYTHING);
    work.undo();
    assert_eq!(fs::read(work.folder.at(".git/index")).unwrap(), staged);
}

#[test]
fn many_files_and_a_folder_below_the_top_are_no_matter() {
    let mut work = Work::new();
    work.turn("for n in $(seq 250); do echo $n >deep/$n.txt; done");
    let full = work.tree();
    let below = work.folder.at("deep");
    let done = undo(&below, &work.turns).unwrap();
    assert_eq!(done.files.len(), 250);
    undo(&below, &[done.trees]).unwrap();
    assert_eq!(work.tree(), full);
}

#[test]
fn what_cannot_be_undone_says_why() {
    let nowhere = Folder::new();
    let why = undo(&nowhere.path, &[]).unwrap_err();
    assert_eq!(why, "this folder is in no git repository");
    let work = Work::new();
    let of = |a: &str, b: &str| undo(&work.folder.path, &[(a.into(), b.into())]).unwrap_err();
    assert_eq!(
        of("--output=x", ""),
        "it is not known what this turn changed"
    );
    let none = "0123456789".repeat(4);
    assert_eq!(
        of(&none, &none[..]),
        "git no longer has the files as they were"
    );
}

#[test]
fn a_file_that_cannot_be_written_is_an_error_and_what_was_done_is_told() {
    let mut work = Work::new();
    work.turn("echo x >deep/made.txt");
    let locked = |mode| {
        let mode = fs::Permissions::from_mode(mode);
        fs::set_permissions(work.folder.at("deep"), mode).unwrap();
    };
    locked(0o555);
    let done = work.undo();
    let is_root = fs::write(work.folder.at("deep/probe"), "").is_ok();
    locked(0o755);
    if !is_root {
        let why = done.failed.unwrap();
        assert!(why.starts_with("deep/made.txt cannot be removed"), "{why}");
        assert_eq!(done.files, []);
    }
}

#[test]
fn a_line_that_is_no_change_is_passed_over() {
    for line in ["", ":", ":1 2 3", "100644 100644 a b M"] {
        assert_eq!(change(line), None, "{line:?}");
    }
}
