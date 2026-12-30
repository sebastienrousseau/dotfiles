// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a turn changed in the project, whichever agent made it: git's tree of
//! the folder before and after, without touching the person's index.

use crate::ignored::{Ignored, is_left_out, of_text, to_text};
use crate::project::{Index, Project};
use std::path::{Path, PathBuf};

pub use crate::project::branch;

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

/// The project of `folder` as it is, with the small files that git ignores and
/// the names of what is left out; or `None` where there is no repository.
#[must_use]
pub fn snapshot(folder: &Path) -> Option<String> {
    let project = Project::of(folder)?;
    project.prepare()?;
    let index = Index::beside(&project)?;
    project.ask_with(&index, &["add", "--all", "--", ":/"])?;
    let ignored = Ignored::of(&project)?;
    project.add_to(&index, &ignored.kept)?;
    let tree = project.ask_with(&index, &["write-tree"])?;
    project.note(tree.trim(), &to_text(&ignored.left_out))
}

/// What was not looked at in one of two snapshots, or in both: nobody knows
/// whether it was made, changed or removed in between.
pub(crate) fn left_out(project: &Project, before: &str, after: &str) -> Vec<String> {
    let mut paths = of_text(&project.noted(before));
    paths.extend(of_text(&project.noted(after)));
    paths
}

/// What git says of `words` in the project of `folder`; "" when it fails.
fn ask(folder: &Path, words: &[&str]) -> String {
    let project = Project::of(folder);
    project.and_then(|p| p.ask(words)).unwrap_or_default()
}

/// Whether `name` is a tree's own name. One from a thread's file could be an
/// option instead, and git has options that write files.
pub(crate) fn is_tree(name: &str) -> bool {
    name.len() >= 40 && name.bytes().all(|b| b.is_ascii_hexdigit())
}

/// The files that differ between two snapshots.
#[must_use]
pub fn between(folder: &Path, before: &str, after: &str) -> Vec<File> {
    if before == after || !is_tree(before) || !is_tree(after) {
        return Vec::new();
    }
    let Some(project) = Project::of(folder) else {
        return Vec::new();
    };
    let words = ["diff", "--numstat", "-z", "--no-renames", before, after];
    let list = project.ask(&words).unwrap_or_default();
    let out = left_out(&project, before, after);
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
    let files = list.split('\0').filter_map(read);
    files.filter(|f| !is_left_out(&out, &f.path)).collect()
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
    ask(folder, &words)
}

/// A worktree of the project in `folder`, on a new branch `dot/NAME`, beside
/// the project.
///
/// # Errors
///
/// What git says when it cannot be made.
pub fn add_worktree(folder: &Path, name: &str) -> Result<PathBuf, String> {
    let project = Project::of(folder).ok_or("this folder is in no git repository")?;
    let name_of = project.root.file_name().unwrap_or_default();
    let beside = format!("{}-{name}", name_of.to_string_lossy());
    let path = project.root.with_file_name(beside);
    project.add_worktree(&path, &format!("dot/{name}"))?;
    Ok(path)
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
    let list = ask(folder, &words);
    list.split('\0')
        .filter(|f| !f.is_empty())
        .take(most)
        .map(str::to_owned)
        .collect()
}

#[cfg(test)]
#[path = "changes_tests.rs"]
mod tests;
