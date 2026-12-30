// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Git in a project that an agent can write to.
//!
//! The agent works in a sandbox; git is run here, outside of it. So nothing in
//! the project may make git run a program, or read and write files that are
//! not the project's. Git is given a repository of our own, see
//! [`crate::store`], and from the project's it has only the objects to read.

use crate::git::{answer, command, fed, names};
use crate::store::{self, Index};
use crate::view;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

/// A git repository, and the folder it is of.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Project {
    /// The folder that holds `.git`.
    pub root: PathBuf,
    /// Where our own repository of it is.
    pub store: PathBuf,
    pub(crate) git: PathBuf,
    pub(crate) common: PathBuf,
    folder: PathBuf,
}

/// The first folder with an entry `.git`, from `folder` up.
fn root_of(folder: &Path) -> Option<PathBuf> {
    let mut above = folder.ancestors();
    let root = above.find(|at| fs::symlink_metadata(at.join(".git")).is_ok())?;
    Some(root.to_owned())
}

/// Whether `path` is a file, and no link to one.
pub(crate) fn is_file(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|kind| kind.is_file())
}

/// Where the text in `file` leads to, from the folder `from`.
fn lead(file: &Path, from: &Path) -> Option<PathBuf> {
    let text = fs::read_to_string(file).ok()?;
    let path = text.trim_end_matches('\n');
    fs::canonicalize(from.join(path.strip_prefix("gitdir: ").unwrap_or(path))).ok()
}

/// Whether the repository `git`, which a file `.git` in `root` points to, says
/// itself that it is of `root`. Another repository does not, and an agent
/// cannot write there.
fn points_back(git: &Path, common: &Path, root: &Path) -> bool {
    if git.parent() == Some(&common.join("worktrees")) {
        return lead(&git.join("gitdir"), git).is_some_and(|back| back == root.join(".git"));
    }
    // A submodule's.
    let mut words = command(Path::new("/"), false);
    words.args(["config", "--no-includes", "--get", "--file"]);
    let back = answer(words.arg(git.join("config")).arg("core.worktree"));
    let back = back.ok().and_then(|path| String::from_utf8(path).ok());
    let leads_to = |path: String| fs::canonicalize(git.join(path.trim_end_matches('\n')));
    git == common && back.is_some_and(|path| leads_to(path).is_ok_and(|at| at == root))
}

/// The repository that the entry `.git` in `root` is, or points to: its own
/// folder, and the one it shares with the project's other worktrees.
fn repository(root: &Path) -> Option<(PathBuf, PathBuf)> {
    let entry = root.join(".git");
    if store::is_folder(&entry) {
        // The sandbox puts an empty one there, so that no agent can.
        let shared = entry.join("commondir");
        let is_alone = fs::symlink_metadata(&shared).is_err()
            || is_file(&shared) && lead(&shared, &entry).as_ref() == Some(&entry);
        return is_alone.then(|| (entry.clone(), entry));
    }
    let git = is_file(&entry).then(|| lead(&entry, root)).flatten()?;
    let common = lead(&git.join("commondir"), &git).unwrap_or_else(|| git.clone());
    points_back(&git, &common, root).then_some((git, common))
}

impl Project {
    /// The project `folder` is in; `None` where there is no repository, or
    /// one that leads elsewhere.
    #[must_use]
    pub fn of(folder: &Path) -> Option<Self> {
        let folder = fs::canonicalize(folder).ok()?;
        let root = root_of(&folder)?;
        let (git, common) = repository(&root)?;
        if !store::is_folder(&common.join("objects")) {
            return None;
        }
        Some(Self {
            store: store::of(&root)?,
            root,
            git,
            common,
            folder,
        })
    }

    /// Git with our own repository, at the top of the project.
    fn command(&self, index: Option<&Index>, private: bool) -> Command {
        let mut command = command(&self.root, private);
        // Without an index of its own it finds none, and so knows no file.
        let none = self.store.join("none");
        command
            .env("GIT_DIR", &self.store)
            .env("GIT_WORK_TREE", &self.root)
            .env("GIT_INDEX_FILE", index.map_or(&none, |i| &i.place.0));
        // What the project has need not be written again. One with names of
        // another kind has nothing to read here.
        if view::kind(&self.common, "objectformat").is_none_or(|kind| kind == "sha1") {
            let theirs = self.common.join("objects").to_string_lossy().into_owned();
            let quoted = theirs.replace('\\', "\\\\").replace('"', "\\\"");
            command.env("GIT_ALTERNATE_OBJECT_DIRECTORIES", format!("\"{quoted}\""));
        }
        command
    }

    /// What git prints for `words`, or `None` when it fails.
    #[must_use]
    pub fn ask(&self, words: &[&str]) -> Option<String> {
        let said = answer(self.command(None, false).args(words)).ok()?;
        Some(String::from_utf8_lossy(&said).into_owned())
    }

    /// The files that `words` make git list. `git ls-files` knows none, so all
    /// are "others".
    #[must_use]
    pub fn list(&self, words: &[&str]) -> Option<Vec<String>> {
        self.list_in(&self.root, words)
    }

    /// The files in the folder that the project was found from, and below it.
    #[must_use]
    pub fn files(&self) -> Vec<String> {
        let mut files = self.list_in(&self.folder, &[]).unwrap_or_default();
        files.retain(|file| !file.ends_with('/'));
        files
    }

    fn list_in(&self, folder: &Path, words: &[&str]) -> Option<Vec<String>> {
        let mut command = self.command(None, false);
        command.current_dir(folder).args(["ls-files", "-z", "-o"]);
        self.leave_out_ignored(&mut command);
        answer(command.args(words)).ok().map(|list| names(&list))
    }

    /// Tells `command` what git ignores in the project.
    fn leave_out_ignored(&self, command: &mut Command) {
        command.arg("--exclude-standard");
        let own = self.common.join("info/exclude");
        if is_file(&own) {
            command.arg("--exclude-from").arg(own);
        }
    }

    /// The files that git keeps for the person although it ignores them: only
    /// the index of the project knows.
    #[must_use]
    pub fn kept_though_ignored(&self) -> Vec<String> {
        let index = self.git.join("index");
        if !is_file(&index) {
            return Vec::new();
        }
        let mut command = self.command(None, false);
        command.env("GIT_INDEX_FILE", index);
        command.args(["ls-files", "-z", "--cached", "--ignored"]);
        self.leave_out_ignored(&mut command);
        names(&answer(&mut command).unwrap_or_default())
    }

    /// Makes `index` hold the files at `paths` as they are, and no other.
    #[must_use]
    pub fn hold(&self, index: &Index, paths: &[String]) -> Option<()> {
        let mut command = self.command(Some(index), false);
        let there = names(&answer(command.args(["ls-files", "-z", "--cached"])).ok()?);
        let wanted: std::collections::BTreeSet<&String> = paths.iter().collect();
        let gone: Vec<_> = there.into_iter().filter(|p| !wanted.contains(p)).collect();
        self.update(index, &["--force-remove"], &gone)?;
        self.update(index, &["--add", "--remove", "--replace"], paths)
    }

    fn update(&self, index: &Index, words: &[&str], paths: &[String]) -> Option<()> {
        if paths.is_empty() {
            return Some(());
        }
        let mut command = self.command(Some(index), false);
        command.arg("update-index").args(words);
        let done = fed(command.args(["-z", "--stdin"]), &paths.join("\0"));
        done.ok().map(drop)
    }

    /// The tree of all that `index` holds, with `text` noted. The same two
    /// have the same name again.
    #[must_use]
    pub fn note(&self, index: &Index, text: &str) -> Option<String> {
        let tree = answer(self.command(Some(index), false).arg("write-tree")).ok()?;
        let tree = String::from_utf8(tree).ok()?;
        let mut command = self.command(None, false);
        for who in ["AUTHOR", "COMMITTER"] {
            for (what, is) in [("NAME", "dot ai"), ("EMAIL", "none"), ("DATE", "@0 +0000")] {
                command.env(format!("GIT_{who}_{what}"), is);
            }
        }
        command.args(["commit-tree", tree.trim_end()]);
        let name = fed(&mut command, &format!("{text}\n")).ok()?;
        Some(String::from_utf8(name).ok()?.trim_end().to_owned())
    }

    /// The text noted with a tree; `None` for one that has none.
    #[must_use]
    pub fn noted(&self, name: &str) -> Option<String> {
        let commit = self.ask(&["cat-file", "commit", name])?;
        let (_, text) = commit.split_once("\n\n")?;
        Some(text.to_owned())
    }

    /// Writes the files at `paths` as they are in `tree`. When they are
    /// `private`, only their owner can read them, from the start.
    ///
    /// # Errors
    ///
    /// What git says when it cannot.
    pub fn restore(&self, tree: &str, paths: &[String], private: bool) -> Result<(), String> {
        let index = Index::of(self);
        let mut command = self.command(Some(&index), private);
        let source = format!("--source={tree}");
        command.args(["restore", "--worktree", &source, "--"]);
        answer(command.args(paths)).map(drop)
    }

    /// Makes a worktree at `path` on a new branch.
    ///
    /// # Errors
    ///
    /// What git says when it cannot be made.
    pub fn add_worktree(&self, path: &Path, branch: &str) -> Result<(), String> {
        view::add_worktree(self, path, branch)
    }
}

/// The branch `folder` is on, or "" where there is none. The file says it, so
/// that no program is started; only a store of another kind needs git.
#[must_use]
pub fn branch(folder: &Path) -> String {
    let Some(root) = fs::canonicalize(folder).ok().and_then(|f| root_of(&f)) else {
        return String::new();
    };
    let entry = root.join(".git");
    let git = fs::read_to_string(&entry).map_or(entry, |text| {
        root.join(text.trim_end().trim_start_matches("gitdir: "))
    });
    let head = fs::read_to_string(git.join("HEAD")).unwrap_or_default();
    match head.trim_end().strip_prefix("ref: refs/heads/") {
        Some(".invalid") => {
            let project = Project::of(folder);
            project.and_then(|p| view::branch(&p)).unwrap_or_default()
        }
        name => name.unwrap_or_default().to_owned(),
    }
}

#[cfg(test)]
#[path = "project_tests.rs"]
pub(crate) mod tests;
