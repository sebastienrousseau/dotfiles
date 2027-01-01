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
    for (before, after) in [("", &none[..]), (&none[..], "")] {
        assert_eq!(of(before, after), "it is not known what this turn changed");
    }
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

#[test]
fn a_changed_list_of_what_git_ignores_costs_no_file() {
    // What git no longer ignores was there before the turn.
    let mut work = Work::new();
    work.sh("echo built/ >>.gitignore; mkdir built; echo x >built/x");
    work.turn("echo >.gitignore");
    work.undo();
    assert_eq!(work.read("secret"), "ignored\n");
    assert_eq!(work.read("built/x"), "x\n");
    // What it ignores since is still there, and may have changed.
    let mut work = Work::new();
    work.turn("echo gone.txt >>.gitignore");
    work.sh("echo person >>gone.txt");
    work.undo();
    assert_eq!(work.read("gone.txt"), "still here\nperson\n");
}

#[test]
fn a_file_only_its_owner_reads_stays_theirs() {
    let mut work = Work::new();
    work.sh("chmod 600 edited.txt");
    work.turn("echo agent >>edited.txt");
    work.undo();
    let mode = fs::metadata(work.folder.at("edited.txt")).unwrap();
    assert_eq!(mode.permissions().mode() & 0o777, 0o600);
}

#[test]
fn what_git_ignores_goes_back_too() {
    let mut work = Work::new();
    work.sh(
        "printf '.env\\nkeys/\\n*.log\\n' >.gitignore; mkdir -p keys/own
        echo a=1 >.env; echo k >keys/own/key; ln -s key keys/own/link; chmod 600 .env keys/own/key",
    );
    let start = work.tree();
    work.turn("echo a=2 >.env; rm -r keys; echo new >made.log");
    let done = work.undo();
    assert_eq!((work.tree(), done.kept), (start, Vec::new()));
    assert_eq!(
        (work.read(".env"), work.read("keys/own/link")),
        ("a=1\n".into(), "k\n".into())
    );
    assert!(!work.folder.at("made.log").exists());
    for name in [".env", "keys/own/key"] {
        let mode = fs::metadata(work.folder.at(name)).unwrap().permissions();
        assert_eq!(mode.mode() & 0o777, 0o600, "{name}");
    }
    let git = fs::read_dir(work.folder.at(".git/objects")).unwrap();
    assert_eq!(git.count(), 2, "info and pack: nothing is in the project");
}

#[test]
fn what_is_too_much_to_keep_is_left_as_it_is() {
    let mut work = Work::new();
    work.sh("printf 'big*\\nmany/\\nnested/\\n' >.gitignore; mkdir many; seq 101 | while read -r n; do : >many/$n; done
        git init -q nested; echo x >nested/x; git -C nested -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m x; head -c 1048577 /dev/zero >big; cp big big2; echo x >big3");
    work.turn("echo small >big; rm big2 many/7; echo y >nested/x; head -c 1048577 /dev/zero >big3; echo >.gitignore");
    let changed = between(&work.folder.path, &work.turns[0].0, &work.turns[0].1);
    let paths: Vec<_> = changed.iter().map(|f| f.path.as_str()).collect();
    assert_eq!(paths, [".gitignore", "big3"]);
    let done = work.undo();
    assert_eq!(done.kept, Vec::<String>::new());
    assert_eq!(
        (work.read("big"), work.read("nested/x")),
        ("small\n".into(), "y\n".into())
    );
    assert!(work.folder.at("many/8").exists() && !work.folder.at("big2").exists());
    assert_eq!(work.read("big3"), "x\n");
}

#[test]
fn a_file_the_person_made_too_large_to_keep_is_left_alone() {
    let mut work = Work::new();
    work.turn("rm secret");
    work.sh("head -c 1048577 /dev/zero >secret");
    assert_eq!(work.undo().kept, ["secret"]);
    assert_eq!(
        fs::metadata(work.folder.at("secret")).unwrap().len(),
        1_048_577
    );
}

#[test]
fn a_project_with_a_strange_name_goes_back_as_well() {
    let mut work = Work::new();
    let odd = work.folder.at("a:b \"c\" \\d");
    fs::create_dir(&odd).unwrap();
    work.sh("cp -R .git edited.txt a:b*/");
    let before = snapshot(&odd).unwrap();
    fs::write(odd.join("edited.txt"), "agent\n").unwrap();
    work.turns = vec![(before, snapshot(&odd).unwrap())];
    undo(&odd, &work.turns).unwrap();
    assert_eq!(
        fs::read_to_string(odd.join("edited.txt")).unwrap(),
        "one\ntwo\n"
    );
}

#[test]
fn what_stands_in_the_place_of_a_file_since_is_not_lost() {
    // Each: what the turn does, what the person does then, and what stays.
    for (turn, person, name, text) in [
        (
            "rm gone.txt",
            "mkdir gone.txt; echo mine >gone.txt/a",
            "gone.txt/a",
            "mine\n",
        ),
        ("rm -r deep", "echo mine >deep", "deep", "mine\n"),
        (
            "rm -r deep",
            "mkdir -p own/er; echo mine >own/a; ln -s own deep",
            "deep/a",
            "mine\n",
        ),
        (
            "rm gone.txt; mkdir gone.txt; echo x >gone.txt/a",
            "echo '*.big' >.git/info/exclude; head -c 2000000 /dev/zero >gone.txt/x.big",
            "gone.txt/a",
            "",
        ),
        (
            "mkdir made; echo x >made/a",
            "mv made own; ln -s own made",
            "own/a",
            "x\n",
        ),
    ] {
        let mut work = Work::new();
        work.turn(turn);
        work.sh(person);
        let done = work.undo();
        assert_eq!((done.kept.len(), done.failed), (1, None), "{person}");
        assert_eq!(work.read(name), text, "{person}");
        assert!(work.folder.at(name.split('/').next().unwrap()).exists());
    }
}

#[test]
fn a_file_comes_back_to_the_byte_whatever_the_project_says_of_its_lines() {
    let mut work = Work::new();
    work.sh("printf '* text=auto ident\\n' >.gitattributes
        printf 'a\\r\\n$Id: mine $\\r\\n' >win.txt; cp win.txt secret");
    let was = work.read("win.txt");
    work.turn("echo x >>win.txt; echo x >>secret; git config core.symlinks false; rm link");
    work.undo();
    assert_eq!(
        (work.read("win.txt"), work.read("secret")),
        (was.clone(), was)
    );
    assert!(
        fs::symlink_metadata(work.folder.at("link"))
            .unwrap()
            .is_symlink()
    );
}

#[test]
fn a_file_that_was_private_is_so_again() {
    let mut work = Work::new();
    work.sh("chmod 600 secret gone.txt; git add gone.txt");
    work.turn("umask 022; echo agent >new; mv new secret; rm gone.txt; echo x >>edited.txt");
    work.undo();
    let mode = |name| {
        fs::metadata(work.folder.at(name))
            .unwrap()
            .permissions()
            .mode()
    };
    assert_eq!(
        [mode("secret"), mode("gone.txt")].map(|m| m & 0o777),
        [0o600; 2]
    );
    assert_ne!(mode("edited.txt") & 0o044, 0, "and no other");
}

#[test]
fn a_repository_in_the_project_is_left_to_itself() {
    let mut work = Work::new();
    work.sh("mkdir sub; cd sub; git init -q; echo mine >a; git add a");
    work.turn("rm -rf sub/.git; echo x >b");
    let done = work.undo();
    assert_eq!(work.read("sub/a"), "mine\n");
    assert!(!work.folder.at("b").exists());
    assert_eq!(done.kept, Vec::<String>::new());
}

#[test]
fn a_file_that_git_was_told_not_to_look_at_is_looked_at() {
    let mut work = Work::new();
    work.sh("git add -A; git update-index --assume-unchanged edited.txt; echo own >>edited.txt");
    work.turn("git update-index --no-assume-unchanged edited.txt; echo x >new");
    work.undo();
    assert_eq!(work.read("edited.txt"), "one\ntwo\nown\n");
    work.turns.clear();
    work.turn("echo agent >edited.txt");
    work.undo();
    assert_eq!(work.read("edited.txt"), "one\ntwo\nown\n");
}

#[test]
fn a_file_that_git_keeps_in_a_folder_it_ignores_goes_back() {
    let mut work = Work::new();
    work.sh(
        "echo many/ >>.gitignore; mkdir many; seq 101 | while read -r n; do echo $n >many/$n; done
        git add -f many/7",
    );
    work.turn("echo agent >many/7; echo agent >many/8");
    let done = work.undo();
    assert_eq!(
        (work.read("many/7"), work.read("many/8")),
        ("7\n".into(), "agent\n".into())
    );
    assert_eq!(done.files.len(), 1);
}

#[test]
fn a_name_that_is_no_text_is_never_touched() {
    use std::os::unix::ffi::OsStrExt;
    let mut work = Work::new();
    let odd = work.folder.path.join(std::ffi::OsStr::from_bytes(b"x\xff"));
    if fs::write(&odd, "mine").is_err() {
        return eprintln!("skipped: this system has no such names");
    }
    work.turn("printf same >'x\u{fffd}'; printf x >\"$(printf 'b\\rc')\"");
    let done = work.undo();
    assert_eq!(done.files.len(), 2);
    assert_eq!(fs::read(&odd).unwrap(), b"mine");
}

#[test]
fn only_a_place_that_no_one_took_is_free() {
    let folder = Folder::new();
    folder.write("file", "");
    folder.write("folder/in", "");
    std::os::unix::fs::symlink("folder", folder.at("link")).unwrap();
    for (path, without, with) in [
        ("none", true, true),
        ("none/below", true, true),
        ("file", false, true),
        ("link", false, true),
        ("folder", false, false),
        ("folder/new", true, true),
        ("file/below", false, false),
        // It would be written where the link leads.
        ("link/new", false, false),
    ] {
        let free = [false, true].map(|is_left| is_free(&folder.path, path, is_left));
        assert_eq!(free, [without, with], "{path}");
    }
}
