// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a turn changed in the project, whichever agent made it: git's tree of
//! the folder before and after, without touching the person's index.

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

fn git(folder: &Path, index: Option<&Path>, words: &[&str]) -> Option<String> {
    let mut command = Command::new("git");
    command
        .arg("-C")
        .arg(folder)
        .args(words)
        .stdin(Stdio::null())
        .stderr(Stdio::null());
    command.env("GIT_OPTIONAL_LOCKS", "0");
    if let Some(index) = index {
        command.env("GIT_INDEX_FILE", index);
    }
    let output = command.output().ok()?;
    let text = String::from_utf8_lossy(&output.stdout).into_owned();
    output.status.success().then_some(text)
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
    static COUNT: AtomicU64 = AtomicU64::new(0);
    let real = git(
        folder,
        None,
        &["rev-parse", "--path-format=absolute", "--git-path", "index"],
    )?;
    let real = PathBuf::from(real.trim_end_matches('\n'));
    let count = COUNT.fetch_add(1, Ordering::Relaxed);
    let index = real.with_file_name(format!("dot-ai-index-{}-{count}", std::process::id()));
    // From a copy, git reads again only what has changed since. Without one,
    // as in a new repository, it reads all.
    let _ = std::fs::copy(&real, &index);
    let tree = git(folder, Some(&index), &["add", "--all", "--", ":/"])
        .and_then(|_| git(folder, Some(&index), &["write-tree"]));
    let _ = std::fs::remove_file(&index);
    tree.map(|t| t.trim().to_owned())
}

/// The files that differ between two snapshots.
#[must_use]
pub fn between(folder: &Path, before: &str, after: &str) -> Vec<File> {
    if before == after {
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
    let mut words = vec![
        "diff",
        "--no-color",
        "--no-ext-diff",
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
    use std::fs::write;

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
        let left = std::fs::read_dir(f.join(".git")).unwrap().flatten();
        let left = left.filter(|e| e.file_name().to_string_lossy().starts_with("dot-ai-index"));
        assert_eq!(left.count(), 0);
    }

    #[test]
    fn a_snapshot_from_a_subfolder_is_of_the_whole_project() {
        let folder = repository();
        let sub = folder.path.join("sub");
        std::fs::create_dir(&sub).unwrap();
        assert_eq!(snapshot(&sub), snapshot(&folder.path));
        assert_eq!(root(&sub), std::fs::canonicalize(&folder.path).unwrap());
        assert_eq!(branch(&sub), "main");
        assert_eq!(files(&folder.path, 9), [".gitignore", "a.txt"]);
        assert_eq!(files(&folder.path, 1).len(), 1);
    }

    #[test]
    fn a_worktree_is_made_beside_the_project_on_its_own_branch() {
        let folder = Folder::new();
        let project = folder.path.join("app");
        std::fs::create_dir(&project).unwrap();
        git(&project, None, &["init", "-q", "-b", "main"]).unwrap();
        assert!(
            add_worktree(&folder.path, "x").is_err(),
            "there is no project"
        );
        let who = [
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@example.com",
            "-c",
            "commit.gpgsign=false",
        ];
        let commit = [
            "-c",
            "core.hooksPath=/dev/null",
            "commit",
            "-q",
            "--allow-empty",
            "-m",
            "x",
        ];
        git(&project, None, &[&who[..], &commit[..]].concat()).unwrap();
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
