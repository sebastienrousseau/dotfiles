// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use crate::project::tests::{commit, git};
use crate::test_folder::Folder;
use fs::write;
use std::fs;

fn repository() -> Folder {
    let folder = Folder::new();
    git(&folder.path, &["init", "-q", "-b", "main"]);
    write(folder.path.join(".gitignore"), "secret\n").unwrap();
    write(folder.path.join("a.txt"), "one\ntwo\n").unwrap();
    folder
}

#[test]
fn a_turn_s_changes_are_counted_by_file() {
    let folder = repository();
    let f = folder.path.as_path();
    let before = snapshot(f).unwrap();
    assert_eq!(snapshot(f).unwrap(), before, "nothing changed");
    assert_eq!(between(f, &before, &before), []);
    write(f.join("a.txt"), "one\n2\n3\n").unwrap();
    write(f.join("new ü\tfile"), "x\n").unwrap();
    write(f.join("secret"), "ignored by git\n").unwrap();
    let after = snapshot(f).unwrap();
    let files = between(f, &before, &after);
    let is = |path: &str, added, removed| File {
        path: path.into(),
        added,
        removed,
    };
    let all = [
        is("a.txt", 2, 1),
        is("new ü\tfile", 1, 0),
        is("secret", 1, 0),
    ];
    assert_eq!(files, all);
    assert!(patch(f, &before, &after, "a.txt").contains("-two\n+2\n+3\n"));
    assert!(!patch(f, &before, &after, "a.txt").contains("new"));
    assert!(patch(f, &before, &after, "").contains("+x\n"));
}

#[test]
fn a_snapshot_leaves_the_person_s_index_as_it_was() {
    let folder = repository();
    let f = folder.path.as_path();
    git(f, &["add", ".gitignore"]);
    let status = git(f, &["status", "--porcelain"]);
    assert!(snapshot(f).is_some());
    assert_eq!(git(f, &["status", "--porcelain"]), status);
    let ours = Project::of(f).unwrap().store;
    assert_eq!(fs::read_dir(ours.join("tmp")).unwrap().count(), 0);
}

#[test]
fn a_snapshot_from_a_subfolder_is_of_the_whole_project() {
    let folder = repository();
    let sub = folder.path.join("sub");
    fs::create_dir(&sub).unwrap();
    assert_eq!(snapshot(&sub), snapshot(&folder.path));
    assert_eq!(
        Project::of(&sub).unwrap().root,
        fs::canonicalize(&folder.path).unwrap()
    );
    assert_eq!(branch(&sub), "main");
    assert_eq!(files(&folder.path, 9), [".gitignore", "a.txt"]);
    assert_eq!(files(&folder.path, 1).len(), 1);
}

#[test]
fn a_tree_that_is_an_option_for_git_is_not_given_to_it() {
    let folder = repository();
    let f = folder.path.as_path();
    let tree = snapshot(f).unwrap();
    let aim = folder.path.join("aim");
    let option = format!("--output={}", aim.display());
    assert_eq!(between(f, &option, &tree), []);
    assert_eq!(patch(f, &tree, &option, ""), "");
    assert!(!aim.exists());
}

#[test]
fn a_worktree_is_made_beside_the_project_on_its_own_branch() {
    let folder = Folder::new();
    let project = folder.path.join("app");
    fs::create_dir(&project).unwrap();
    git(&project, &["init", "-q", "-b", "main"]);
    assert!(
        add_worktree(&folder.path, "x").is_err(),
        "there is no project"
    );
    commit(&project);
    let made = add_worktree(&project, "1a").unwrap();
    assert!(made.ends_with("app-1a"));
    assert_eq!(branch(&made), "dot/1a");
    assert!(add_worktree(&project, "1a").is_err(), "it is there already");
}

#[test]
fn a_folder_without_git_has_no_snapshot() {
    let folder = Folder::new();
    assert_eq!(snapshot(&folder.path), None);
    assert_eq!(branch(&folder.path), "");
    assert_eq!(Project::of(&folder.path), None);
    assert_eq!(files(&folder.path, 9), Vec::<String>::new());
}

#[test]
fn a_tree_has_a_long_name_of_hexadecimal_digits() {
    for (name, is) in [
        ("0123456789abcdef".repeat(3), true),
        ("0123456789".repeat(4), true),
        ("012345678".repeat(4), false),
        ("x".repeat(40), false),
    ] {
        assert_eq!(is_tree(&name), is, "{name}");
    }
}

#[test]
fn the_first_file_of_an_empty_project_is_seen() {
    let folder = Folder::new();
    let f = folder.path.as_path();
    git(f, &["init", "-q"]);
    let before = snapshot(f).unwrap();
    folder.write("made.txt", "x\n");
    let after = snapshot(f).unwrap();
    assert_eq!(between(f, &before, &after).len(), 1);
    fs::remove_file(folder.at("made.txt")).unwrap();
    assert_eq!(snapshot(f).unwrap(), before);
}

#[test]
fn a_snapshot_reads_again_only_what_changed() {
    let folder = Folder::new();
    git(folder.path.as_path(), &["init", "-q"]);
    folder.write("a.txt", "one");
    let _ = snapshot(&folder.path).unwrap();
    let store = crate::project::Project::of(&folder.path).unwrap().store;
    assert!(store.join("index").is_file(), "it is left for the next one");
}
