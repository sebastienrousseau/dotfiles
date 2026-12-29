// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a turn changed in the project, whichever agent made it: git's tree of
//! the folder before and after, without touching the person's index.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};

/// One changed file.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct File {
    /// Its path in the project.
    pub path: String,
    /// Lines added; none are counted in a file that is no text.
    pub added: u64,
    /// Lines removed.
    pub removed: u64,
}

/// Settings that a project could use to have its own programs run. An agent
/// in the sandbox can write them; git is run here, outside of it.
const NO_PROGRAMS: [&str; 4] = ["-c", "core.fsmonitor=", "-c", "core.hooksPath=/dev/null"];

fn git(folder: &Path, index: Option<&Index>, words: &[&str]) -> Option<String> {
    let mut command = Command::new("git");
    command
        .args(NO_PROGRAMS)
        .arg("-C")
        .arg(folder)
        .args(words)
        .stdin(Stdio::null())
        .stderr(Stdio::null());
    command.env("GIT_OPTIONAL_LOCKS", "0");
    // An object that is missing is not fetched: the project says how, and
    // that is a program too.
    command.env("GIT_NO_LAZY_FETCH", "1");
    command.env("GIT_ALLOW_PROTOCOL", "none");
    if let Some(index) = index {
        command.env("GIT_INDEX_FILE", &index.path);
        command.env("GIT_CONFIG_COUNT", index.settings.len().to_string());
        for (i, (key, value)) in index.settings.iter().enumerate() {
            command.env(format!("GIT_CONFIG_KEY_{i}"), key);
            command.env(format!("GIT_CONFIG_VALUE_{i}"), value);
        }
    }
    let output = command.output().ok()?;
    let text = String::from_utf8_lossy(&output.stdout).into_owned();
    output.status.success().then_some(text)
}

/// An index of our own, gone when it is dropped, and the settings that turn
/// the project's filters off for it.
struct Index {
    path: PathBuf,
    settings: Vec<(String, &'static str)>,
}

impl Index {
    /// Beside `real`, and from a copy of it: git reads again only what has
    /// changed since. Without one, as in a new repository, it reads all.
    fn beside(real: &Path, settings: Vec<(String, &'static str)>) -> Option<Self> {
        static COUNT: AtomicU64 = AtomicU64::new(0);
        let count = COUNT.fetch_add(1, Ordering::Relaxed);
        let name = format!("dot-ai-index-{}-{count}", std::process::id());
        let path = real.with_file_name(name);
        if let Ok(mut from) = fs::File::open(real) {
            // Only a new file will do: one that is there may be a link that
            // leads anywhere.
            let mut options = fs::OpenOptions::new();
            let mut to = options.write(true).create_new(true).open(&path).ok()?;
            let _ = std::io::copy(&mut from, &mut to);
        }
        Some(Self { path, settings })
    }
}

impl Drop for Index {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

/// The settings that turn off each filter the project itself brings. Those of
/// the person, such as git-lfs, stay.
fn no_filters(folder: &Path) -> Vec<(String, &'static str)> {
    let words = [
        "config",
        "--show-scope",
        "--name-only",
        "-z",
        "--get-regexp",
        r"^filter\..*\.(clean|process|required)$",
    ];
    let list = git(folder, None, &words).unwrap_or_default();
    let mut parts = list.split('\0');
    let mut settings = Vec::new();
    while let (Some(scope), Some(key)) = (parts.next(), parts.next()) {
        if matches!(scope, "local" | "worktree") {
            let is_flag = key.ends_with(".required");
            settings.push((key.to_owned(), if is_flag { "false" } else { "" }));
        }
    }
    settings
}

/// The branch `folder` is on, or "" where there is none.
#[must_use]
pub fn branch(folder: &Path) -> String {
    let name = git(folder, None, &["branch", "--show-current"]).unwrap_or_default();
    name.trim().to_owned()
}

/// The project `folder` is in: its git root, or itself.
#[must_use]
pub fn root(folder: &Path) -> PathBuf {
    let top = git(folder, None, &["rev-parse", "--show-toplevel"]);
    top.map_or_else(
        || folder.to_owned(),
        |t| PathBuf::from(t.trim_end_matches('\n')),
    )
}

/// The tree of all in `folder` that git does not ignore, or `None` where
/// there is no repository.
#[must_use]
pub fn snapshot(folder: &Path) -> Option<String> {
    let words = ["rev-parse", "--path-format=absolute", "--git-path", "index"];
    let real = git(folder, None, &words)?;
    let real = PathBuf::from(real.trim_end_matches('\n'));
    let index = Index::beside(&real, no_filters(folder))?;
    git(folder, Some(&index), &["add", "--all", "--", ":/"])?;
    let tree = git(folder, Some(&index), &["write-tree"])?;
    Some(tree.trim().to_owned())
}

/// Whether `name` is a tree's own name. One from a thread's file could be an
/// option instead, and git has options that write files.
fn is_tree(name: &str) -> bool {
    name.len() >= 40 && name.bytes().all(|b| b.is_ascii_hexdigit())
}

/// The files that differ between two snapshots.
#[must_use]
pub fn between(folder: &Path, before: &str, after: &str) -> Vec<File> {
    if before == after || !is_tree(before) || !is_tree(after) {
        return Vec::new();
    }
    let words = ["diff", "--numstat", "-z", "--no-renames", before, after];
    let list = git(folder, None, &words).unwrap_or_default();
    let read = |entry: &str| {
        let mut parts = entry.splitn(3, '\t');
        let (added, removed) = (parts.next()?, parts.next()?);
        let path = parts.next()?.to_owned();
        let count = |n: &str| n.parse().unwrap_or_default();
        Some(File {
            path,
            added: count(added),
            removed: count(removed),
        })
    };
    list.split('\0').filter_map(read).collect()
}

/// The change of one file, or of all with `path` "", as a patch.
#[must_use]
pub fn patch(folder: &Path, before: &str, after: &str, path: &str) -> String {
    if !is_tree(before) || !is_tree(after) {
        return String::new();
    }
    let mut words = vec![
        "diff",
        "--no-color",
        "--no-ext-diff",
        "--no-textconv",
        "--no-renames",
        before,
        after,
    ];
    let from_top = format!(":(top,literal){path}");
    if !path.is_empty() {
        words.extend(["--", &from_top]);
    }
    git(folder, None, &words).unwrap_or_default()
}

/// A worktree of the project in `folder`, on a new branch `dot/NAME`, beside
/// the project.
///
/// # Errors
///
/// What git says when it cannot be made.
pub fn add_worktree(folder: &Path, name: &str) -> Result<PathBuf, String> {
    let root = root(folder);
    let project = root.file_name().unwrap_or_default().to_string_lossy();
    let path = root.with_file_name(format!("{project}-{name}"));
    let output = Command::new("git")
        .arg("-C")
        .arg(&root)
        .args(["worktree", "add", "-b", &format!("dot/{name}")])
        .arg(&path)
        .stdin(Stdio::null())
        .output()
        .map_err(|error| error.to_string())?;
    if output.status.success() {
        return Ok(path);
    }
    let said = String::from_utf8_lossy(&output.stderr);
    Err(said.lines().last().unwrap_or("git failed").to_owned())
}

/// The files of the project that git does not ignore, at most `most`.
#[must_use]
pub fn files(folder: &Path, most: usize) -> Vec<String> {
    let words = [
        "ls-files",
        "-z",
        "--cached",
        "--others",
        "--exclude-standard",
    ];
    let list = git(folder, None, &words).unwrap_or_default();
    list.split('\0')
        .filter(|f| !f.is_empty())
        .take(most)
        .map(str::to_owned)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;
    use fs::write;

    fn repository() -> Folder {
        let folder = Folder::new();
        git(&folder.path, None, &["init", "-q", "-b", "main"]).unwrap();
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
        write(f.join("secret"), "not looked at").unwrap();
        let after = snapshot(f).unwrap();
        let files = between(f, &before, &after);
        let is = |path: &str, added, removed| File {
            path: path.into(),
            added,
            removed,
        };
        assert_eq!(files, [is("a.txt", 2, 1), is("new ü\tfile", 1, 0)]);
        assert!(patch(f, &before, &after, "a.txt").contains("-two\n+2\n+3\n"));
        assert!(!patch(f, &before, &after, "a.txt").contains("new"));
        assert!(patch(f, &before, &after, "").contains("+x\n"));
    }

    #[test]
    fn a_snapshot_leaves_the_person_s_index_as_it_was() {
        let folder = repository();
        let f = folder.path.as_path();
        git(f, None, &["add", ".gitignore"]).unwrap();
        let status = git(f, None, &["status", "--porcelain"]).unwrap();
        assert!(snapshot(f).is_some());
        assert_eq!(git(f, None, &["status", "--porcelain"]).unwrap(), status);
        let left = fs::read_dir(f.join(".git")).unwrap().flatten();
        let left = left.filter(|e| e.file_name().to_string_lossy().starts_with("dot-ai-index"));
        assert_eq!(left.count(), 0);
    }

    #[test]
    fn a_snapshot_from_a_subfolder_is_of_the_whole_project() {
        let folder = repository();
        let sub = folder.path.join("sub");
        fs::create_dir(&sub).unwrap();
        assert_eq!(snapshot(&sub), snapshot(&folder.path));
        assert_eq!(root(&sub), fs::canonicalize(&folder.path).unwrap());
        assert_eq!(branch(&sub), "main");
        assert_eq!(files(&folder.path, 9), [".gitignore", "a.txt"]);
        assert_eq!(files(&folder.path, 1).len(), 1);
    }

    fn commit(folder: &Path) {
        let words = "-c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
             commit -q --allow-empty -m x";
        let words: Vec<&str> = words.split_whitespace().collect();
        git(folder, None, &words).unwrap();
    }

    /// A script that leaves a sign that it ran.
    fn trap(folder: &Folder) -> (String, PathBuf) {
        let (script, sign) = (folder.path.join("trap.sh"), folder.path.join("ran"));
        write(
            &script,
            format!("#!/bin/sh\ntouch '{}'\nexit 1\n", sign.display()),
        )
        .unwrap();
        fs::set_permissions(&script, std::os::unix::fs::PermissionsExt::from_mode(0o700)).unwrap();
        (script.to_string_lossy().into_owned(), sign)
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
            git(f, None, &["config", key, &script]).unwrap();
        }
        git(f, None, &["config", "filter.a=b.required", "true"]).unwrap();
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
        git(&inner, None, &["init", "-q"]).unwrap();
        write(inner.join("b.txt"), "one\n").unwrap();
        git(&inner, None, &["add", "b.txt"]).unwrap();
        commit(&inner);
        assert!(snapshot(f).is_some());
        write(inner.join(".gitattributes"), "* filter=x\n").unwrap();
        for key in ["core.fsmonitor", "filter.x.clean"] {
            git(&inner, None, &["config", key, &script]).unwrap();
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
        let blob = git(f, None, &["rev-parse", &format!("{before}:a.txt")]).unwrap();
        let (first, rest) = blob.trim().split_at(2);
        fs::remove_file(f.join(".git/objects").join(first).join(rest)).unwrap();
        for (key, value) in [
            ("core.repositoryformatversion", "1"),
            ("extensions.partialClone", "origin"),
            ("remote.origin.url", "."),
            ("remote.origin.promisor", "true"),
            ("remote.origin.uploadpack", script.as_str()),
            ("protocol.file.allow", "always"),
        ] {
            git(f, None, &["config", key, value]).unwrap();
        }
        let _ = patch(f, &before, &after, "");
        let _ = between(f, &before, &after);
        assert!(!sign.exists(), "a program of the project ran");
    }

    #[test]
    fn a_snapshot_does_not_write_through_a_link_that_was_laid_for_it() {
        let (folder, outside) = (repository(), Folder::new());
        let f = folder.path.as_path();
        git(f, None, &["add", ".gitignore"]).unwrap();
        let precious = outside.write("precious", "mine");
        for count in 0..500 {
            let name = format!(".git/dot-ai-index-{}-{count}", std::process::id());
            std::os::unix::fs::symlink(&precious, f.join(name)).unwrap();
        }
        let _ = snapshot(f);
        assert_eq!(fs::read_to_string(&precious).unwrap(), "mine");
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
        git(&project, None, &["init", "-q", "-b", "main"]).unwrap();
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
        assert_eq!(root(&folder.path), folder.path);
        assert_eq!(files(&folder.path, 9), Vec::<String>::new());
    }
}
