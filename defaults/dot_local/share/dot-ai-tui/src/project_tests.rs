// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What an agent could write into its project, and what must not come of it.

use super::*;
use crate::changes::{File, add_worktree, between, files, patch, snapshot};
use crate::test_folder::Folder;
use std::fs::write;
use std::os::unix::fs::symlink;

/// Git as the person has it, with nobody's settings.
pub(crate) fn git(folder: &Path, words: &[&str]) -> String {
    let mut run = Command::new("git");
    for (name, _) in std::env::vars_os().filter(|(name, _)| !is_kept(name)) {
        run.env_remove(name);
    }
    let run = run
        .args(["-c", "user.name=t", "-c", "user.email=t@example.com"])
        .args(["-c", "protocol.file.allow=always"])
        // No tidying in the background, which would change files later on.
        .args(["-c", "maintenance.auto=false", "-c", "gc.auto=0"])
        .args(words)
        .current_dir(folder)
        .env("GIT_CONFIG_GLOBAL", "/dev/null")
        // To read our snapshots; it writes to its own.
        .env(
            "GIT_ALTERNATE_OBJECT_DIRECTORIES",
            folder.join(".git/dot-ai/objects"),
        )
        .output()
        .unwrap();
    let said = String::from_utf8_lossy(&run.stderr);
    assert!(run.status.success(), "git {words:?}: {said}");
    String::from_utf8_lossy(&run.stdout).trim_end().to_owned()
}

pub(crate) fn commit(folder: &Path) {
    git(folder, &["add", "--all"]);
    git(folder, &["commit", "-q", "--allow-empty", "-m", "x"]);
}

fn repository() -> Folder {
    let folder = Folder::new();
    git(&folder.path, &["init", "-q", "-b", "main"]);
    folder.write("a.txt", "one\ntwo\n");
    folder
}

/// A script that leaves a sign that it ran.
fn trap(folder: &Folder) -> (String, PathBuf) {
    let sign = folder.path.join("ran");
    let text = format!("#!/bin/sh\ntouch '{}'\nexit 1\n", sign.display());
    let script = folder.program("trap.sh", text);
    (script.to_string_lossy().into_owned(), sign)
}

/// A home with a key in it, and whether the project holds the key by now.
fn home() -> (Folder, impl Fn(&Path) -> bool) {
    let home = Folder::new();
    let key = home.write(".ssh/key", "the person's own key\n");
    let holds = move |project: &Path| {
        let name = git(project, &["hash-object", key.to_str().unwrap()]);
        let (first, rest) = name.split_at(2);
        let stores = [".git/objects", ".git/dot-ai/objects"];
        let mut stores = stores.map(|s| project.join(s)).into_iter();
        stores.any(|store| store.join(first).join(rest).exists())
    };
    (home, holds)
}

#[test]
fn a_project_cannot_make_a_snapshot_run_its_programs() {
    let (folder, outside) = (repository(), Folder::new());
    let f = folder.path.as_path();
    let (script, sign) = trap(&outside);
    write(f.join(".gitattributes"), "*.txt filter=a=b diff=d\n").unwrap();
    let hook = f.join(".git/hooks/post-index-change");
    fs::create_dir_all(hook.parent().unwrap()).unwrap();
    fs::copy(&script, &hook).unwrap();
    for key in [
        "core.fsmonitor",
        "filter.a=b.clean",
        "filter.a=b.process",
        "diff.d.textconv",
        "diff.d.command",
        "diff.external",
    ] {
        git(f, &["config", key, &script]);
    }
    git(f, &["config", "filter.a=b.required", "true"]);
    let before = snapshot(f);
    assert!(!sign.exists(), "a program of the project ran");
    let before = before.unwrap();
    write(f.join("a.txt"), "changed\n").unwrap();
    let after = snapshot(f).unwrap();
    assert_eq!(between(f, &before, &after)[0].path, "a.txt");
    assert!(patch(f, &before, &after, "a.txt").contains("+changed"));
    assert!(files(f, 9).contains(&"a.txt".to_owned()));
    assert!(!sign.exists(), "a program of the project ran");
}

#[test]
fn a_repository_in_the_project_cannot_run_its_programs_either() {
    let (folder, outside) = (repository(), Folder::new());
    let f = folder.path.as_path();
    let (script, sign) = trap(&outside);
    let inner = f.join("inner");
    fs::create_dir(&inner).unwrap();
    git(&inner, &["init", "-q"]);
    write(inner.join("b.txt"), "one\n").unwrap();
    git(&inner, &["add", "b.txt"]);
    commit(&inner);
    assert!(snapshot(f).is_some());
    write(inner.join(".gitattributes"), "* filter=x\n").unwrap();
    for key in ["core.fsmonitor", "filter.x.clean"] {
        git(&inner, &["config", key, &script]);
    }
    write(inner.join("b.txt"), "two\n").unwrap();
    assert!(snapshot(f).is_some());
    assert!(!sign.exists(), "a program of the inner repository ran");
}

#[test]
fn a_change_that_is_missing_is_not_fetched_by_a_program_of_the_project() {
    let (folder, outside) = (repository(), Folder::new());
    let f = folder.path.as_path();
    let (script, sign) = trap(&outside);
    let before = snapshot(f).unwrap();
    write(f.join("a.txt"), "changed\n").unwrap();
    let after = snapshot(f).unwrap();
    let blob = git(f, &["rev-parse", &format!("{before}:a.txt")]);
    let (first, rest) = blob.trim().split_at(2);
    fs::remove_file(f.join(".git/dot-ai/objects").join(first).join(rest)).unwrap();
    for (key, value) in [
        ("core.repositoryformatversion", "1"),
        ("extensions.partialClone", "origin"),
        ("remote.origin.url", "."),
        ("remote.origin.promisor", "true"),
        ("remote.origin.uploadpack", script.as_str()),
        ("protocol.file.allow", "always"),
    ] {
        git(f, &["config", key, value]);
    }
    let _ = patch(f, &before, &after, "");
    let _ = between(f, &before, &after);
    assert!(!sign.exists(), "a program of the project ran");
}

#[test]
fn a_snapshot_does_not_write_through_a_link_that_was_laid_for_it() {
    let (folder, outside) = (repository(), Folder::new());
    let f = folder.path.as_path();
    git(f, &["add", "a.txt"]);
    let precious = outside.write("precious", "mine");
    for count in 0..500 {
        let name = format!(".git/dot-ai-index-{}-{count}", std::process::id());
        std::os::unix::fs::symlink(&precious, f.join(name)).unwrap();
    }
    let _ = snapshot(f);
    assert_eq!(fs::read_to_string(&precious).unwrap(), "mine");
}

#[test]
fn a_project_cannot_name_another_folder_as_its_own() {
    let (home, holds) = home();
    let outside = home.path.to_str().unwrap();
    let is_safe = |f: &Path, how: &str| {
        let tree = snapshot(f).expect(how);
        assert_eq!(
            git(f, &["ls-tree", "-r", "--name-only", &tree]),
            "a.txt",
            "{how}"
        );
        assert!(!holds(f), "{how}: the key is in the project");
        assert_eq!(files(f, 9), ["a.txt"], "{how}");
    };
    let folder = repository();
    let f = folder.path.as_path();
    git(f, &["config", "core.worktree", outside]);
    is_safe(f, "core.worktree");
    let folder = repository();
    let f = folder.path.as_path();
    folder.write(".git/more", format!("[core]\n\tworktree = {outside}\n"));
    git(f, &["config", "include.path", "more"]);
    is_safe(f, "include.path");
    let folder = repository();
    let f = folder.path.as_path();
    folder.write(
        ".git/config.worktree",
        format!("[core]\n\tworktree = {outside}\n"),
    );
    git(f, &["config", "extensions.worktreeConfig", "true"]);
    is_safe(f, "config.worktree");
}

/// Every file below `folder`, with its size.
fn listing(folder: &Path) -> Vec<(PathBuf, u64)> {
    let mut all = Vec::new();
    for entry in fs::read_dir(folder).unwrap().flatten() {
        let about = entry.metadata().unwrap();
        if about.is_dir() {
            all.extend(listing(&entry.path()));
        } else {
            all.push((entry.path(), about.len()));
        }
    }
    all.sort();
    all
}

#[test]
fn a_project_cannot_have_its_changes_written_into_another_repository() {
    let other = repository();
    commit(&other.path);
    let at = other.path.join(".git");
    let was = listing(&at);
    let is_refused = |f: &Path, how: &str| {
        assert_eq!(snapshot(f), None, "{how}");
        assert_eq!(files(f, 9), Vec::<String>::new(), "{how}");
        assert!(add_worktree(f, "x").is_err(), "{how}");
        assert_eq!(listing(&at), was, "{how}");
    };
    let folder = Folder::new();
    folder.write("mine.txt", "x\n");
    folder.write(".git", format!("gitdir: {}\n", at.display()));
    is_refused(&folder.path, "a file .git");
    let folder = Folder::new();
    symlink(&at, folder.path.join(".git")).unwrap();
    folder.write("mine.txt", "x\n");
    is_refused(&folder.path, "a link .git");
    let folder = repository();
    folder.write(".git/commondir", at.to_str().unwrap());
    is_refused(&folder.path, "commondir");
    let folder = repository();
    fs::remove_dir_all(folder.path.join(".git/objects")).unwrap();
    symlink(at.join("objects"), folder.path.join(".git/objects")).unwrap();
    is_refused(&folder.path, "a link to the objects");
}

#[test]
fn a_worktree_of_another_project_is_not_taken_for_this_one() {
    let other = repository();
    commit(&other.path);
    let made = add_worktree(&other.path, "side").unwrap();
    let folder = Folder::new();
    folder.write("mine.txt", "x\n");
    fs::copy(made.join(".git"), folder.path.join(".git")).unwrap();
    assert_eq!(Project::of(&folder.path), None);
    fs::remove_dir_all(made).unwrap();
}

#[test]
fn a_real_worktree_goes_on_working() {
    let folder = repository();
    commit(&folder.path);
    for (name, link) in [("one", "false"), ("two", "true")] {
        git(&folder.path, &["config", "worktree.useRelativePaths", link]);
        let made = add_worktree(&folder.path, name).unwrap();
        assert_eq!(branch(&made), format!("dot/{name}"));
        let before = snapshot(&made).unwrap();
        write(made.join("a.txt"), "one\n").unwrap();
        let after = snapshot(&made).unwrap();
        assert_eq!(between(&made, &before, &after), [change("a.txt", 0, 1)]);
        assert!(patch(&made, &before, &after, "a.txt").contains("-two"));
        fs::remove_dir_all(made).unwrap();
    }
}

fn change(path: &str, added: u64, removed: u64) -> File {
    let path = path.to_owned();
    File {
        path,
        added,
        removed,
    }
}

#[test]
fn a_real_submodule_goes_on_working() {
    let (library, folder) = (repository(), repository());
    commit(&library.path);
    let from = library.path.to_str().unwrap();
    git(&folder.path, &["submodule", "add", "-q", from, "lib"]);
    let sub = folder.path.join("lib");
    assert_eq!(branch(&sub), "main");
    let before = snapshot(&sub).unwrap();
    write(sub.join("b.txt"), "x\n").unwrap();
    let after = snapshot(&sub).unwrap();
    assert_eq!(between(&sub, &before, &after), [change("b.txt", 1, 0)]);
    assert!(
        snapshot(&folder.path).is_some(),
        "so does the project it is in"
    );
}

#[test]
fn an_index_that_is_a_link_is_not_copied_to_where_the_agent_reads() {
    let (home, _) = home();
    let folder = repository();
    symlink(home.path.join(".ssh/key"), folder.path.join(".git/index")).unwrap();
    let project = Project::of(&folder.path).unwrap();
    assert!(Index::beside(&project).is_none());
    assert_eq!(snapshot(&folder.path), None);
}

#[test]
fn the_person_s_environment_does_not_lead_git_elsewhere() {
    for name in [
        "GIT_DIR",
        "GIT_WORK_TREE",
        "GIT_OBJECT_DIRECTORY",
        "GIT_CONFIG_COUNT",
    ] {
        assert!(!is_kept(OsStr::new(name)), "{name}");
    }
    for name in ["PATH", "HOME", "GIT_CONFIG_GLOBAL"] {
        assert!(is_kept(OsStr::new(name)), "{name}");
    }
    // The same in a process that has them: these tests, run by this one.
    let other = repository();
    let at = other.path.join(".git");
    let was = listing(&at);
    let words = [
        "--exact",
        "changes::tests::a_turn_s_changes_are_counted_by_file",
    ];
    let run = Command::new(std::env::current_exe().unwrap())
        .args(words)
        .env("GIT_DIR", &at)
        .env("GIT_WORK_TREE", &other.path)
        .env("GIT_OBJECT_DIRECTORY", at.join("objects"))
        .env("GIT_INDEX_FILE", at.join("index"))
        .output()
        .unwrap();
    let said = String::from_utf8_lossy(&run.stdout);
    assert!(run.status.success() && said.contains("1 passed"), "{said}");
    assert_eq!(listing(&at), was);
}

#[test]
fn the_branch_is_read_without_git_where_it_can_be() {
    let folder = repository();
    let f = folder.path.as_path();
    assert_eq!(branch(f), "main");
    git(
        f,
        &[
            "checkout",
            "-q",
            "-b",
            "feat/a b".replace(' ', "-").as_str(),
        ],
    );
    assert_eq!(branch(f), "feat/a-b");
    commit(f);
    git(f, &["checkout", "-q", "--detach"]);
    assert_eq!(branch(f), "");
    assert_eq!(branch(Path::new("/no/such/folder")), "");
}

#[test]
fn a_store_of_another_kind_is_asked_for_its_branch() {
    let folder = Folder::new();
    let words = ["init", "-q", "-b", "side", "--ref-format=reftable"];
    let mut made = Command::new("git");
    let made = made.args(words).current_dir(&folder.path);
    if !made.output().unwrap().status.success() {
        return eprintln!("skipped: this git has no other kind");
    }
    assert_eq!(branch(&folder.path), "side");
}

#[test]
fn objects_borrowed_from_another_repository_leave_it_as_it_was() {
    let other = repository();
    commit(&other.path);
    let at = other.path.join(".git");
    let was = listing(&at);
    let folder = repository();
    let borrowed = format!("{}\n", at.join("objects").display());
    folder.write(".git/objects/info/alternates", borrowed);
    folder.write("mine.txt", "x\n");
    let tree = snapshot(&folder.path).unwrap();
    let names = git(&folder.path, &["ls-tree", "--name-only", &tree]);
    assert_eq!((names.as_str(), listing(&at)), ("a.txt\nmine.txt", was));
}

#[test]
fn the_filters_of_the_person_stay_and_those_of_the_project_do_not() {
    let list = "global\0filter.lfs.clean\0local\0filter.a.clean\0\
                worktree\0filter.a.required\0system\0filter.b.process\0";
    let off = [("filter.a.clean", ""), ("filter.a.required", "false")];
    assert_eq!(own_filters(list), off.map(|(k, v)| (k.to_owned(), v)));
}

#[test]
fn a_git_that_is_not_there_says_so() {
    assert!(answer(&mut Command::new("/no/such/git")).is_err());
}
