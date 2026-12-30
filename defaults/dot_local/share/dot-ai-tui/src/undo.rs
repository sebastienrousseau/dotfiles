// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Puts the project's files back as they were before some turns, whatever
//! changed them: an edit, a command, or a helper of the agent's. What someone
//! else has changed since is left as it is.

use crate::changes::{File, between, is_tree, left_out, snapshot};
use crate::ignored::is_left_out;
use crate::project::Project;
use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;

/// How many files one call of git is given: its arguments have an end.
const AT_ONCE: usize = 100;

/// What a file is in a tree: its mode and the name of its content.
type Entry = (String, String);

/// What some turns did to a file.
#[derive(Debug)]
struct Way {
    /// The tree that has it as it was before.
    from: String,
    /// What it was there; `None` where there was no such file.
    was: Option<Entry>,
    /// What the last of the turns left.
    left: Option<Entry>,
    /// Someone else changed it between two of the turns.
    is_shared: bool,
}

/// What came of it.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Undone {
    /// The trees before and after.
    pub trees: (String, String),
    /// The files that are now as they were.
    pub files: Vec<File>,
    /// Those that someone else has changed since, which are left alone.
    pub kept: Vec<String>,
    /// Why the rest could not be put back.
    pub failed: Option<String>,
}

/// Undoes `turns` in `folder`, the first of them first: the trees before and
/// after each.
///
/// # Errors
///
/// When there is no repository, or git no longer has what the files were.
pub fn undo(folder: &Path, turns: &[(String, String)]) -> Result<Undone, String> {
    let project = Project::of(folder).ok_or("this folder is in no git repository")?;
    let now = snapshot(folder).ok_or("git cannot read this project")?;
    let ways = ways(&project, turns)?;
    let there = entries(&project, &now, ways.keys())?;
    let unseen = left_out(&project, &now, "");
    let is_as_left = |path: &String, way: &Way| {
        let is_same = there.get(path) == way.left.as_ref() && !is_left_out(&unseen, path);
        is_same && !way.is_shared
    };
    let (back, others): (BTreeMap<_, _>, BTreeMap<_, _>) = ways
        .into_iter()
        .partition(|(path, way)| is_as_left(path, way));
    let failed = put_back(&project, &back).err();
    // Also after a failure: what was done can be undone.
    let after = snapshot(folder).unwrap_or_else(|| now.clone());
    Ok(Undone {
        files: between(folder, &now, &after),
        trees: (now, after),
        kept: others.into_keys().collect(),
        failed,
    })
}

/// What the turns did, file by file.
fn ways(project: &Project, turns: &[(String, String)]) -> Result<BTreeMap<String, Way>, String> {
    let mut found: BTreeMap<String, Way> = BTreeMap::new();
    for (before, after) in turns {
        if !is_tree(before) || !is_tree(after) {
            return Err("it is not known what this turn changed".to_owned());
        }
        let words = ["diff-tree", "-r", "-z", "--no-renames", before, after];
        let list = project.ask(&words);
        let list = list.ok_or("git no longer has the files as they were")?;
        let mut parts = list.split('\0');
        let out = left_out(project, before, after);
        while let (Some(what), Some(path)) = (parts.next(), parts.next()) {
            if is_left_out(&out, path) {
                continue;
            }
            let (was, left) = change(what).ok_or("git answered in another way")?;
            if let Some(way) = found.get_mut(path) {
                way.is_shared |= way.left != was;
                way.left = left;
                continue;
            }
            let way = Way {
                from: before.clone(),
                was,
                left,
                is_shared: false,
            };
            found.insert(path.to_owned(), way);
        }
    }
    Ok(found)
}

/// Reads `:MODE MODE NAME NAME STATUS`: what a file was, and what it is.
fn change(what: &str) -> Option<(Option<Entry>, Option<Entry>)> {
    let mut words = what.strip_prefix(':')?.split(' ');
    let modes = (words.next()?, words.next()?);
    let names = (words.next()?, words.next()?);
    let entry = |mode: &str, name: &str| {
        let is_there = mode != "000000";
        is_there.then(|| (mode.to_owned(), name.to_owned()))
    };
    Some((entry(modes.0, names.0), entry(modes.1, names.1)))
}

/// What the files at `paths` are in `tree`.
fn entries<'a>(
    project: &Project,
    tree: &str,
    paths: impl Iterator<Item = &'a String>,
) -> Result<BTreeMap<String, Entry>, String> {
    let wanted: BTreeSet<&str> = paths.map(String::as_str).collect();
    let list = project.ask(&["ls-tree", "-r", "-z", "--full-tree", tree]);
    let list = list.ok_or("git cannot read this project")?;
    let read = |line: &str| {
        // MODE TYPE NAME, a tab and the path.
        let (what, path) = line.split_once('\t')?;
        let mut words = what.split(' ');
        let entry = (words.next()?.to_owned(), words.nth(1)?.to_owned());
        wanted.contains(path).then(|| (path.to_owned(), entry))
    };
    Ok(list.split('\0').filter_map(read).collect())
}

fn put_back(project: &Project, back: &BTreeMap<String, Way>) -> Result<(), String> {
    // First what was not there: a folder may have to become a file again.
    let is_new = |way: &Way| way.was.is_none() && way.left.is_some();
    for (path, _) in back.iter().filter(|(_, way)| is_new(way)) {
        remove(&project.root, path)?;
    }
    let list = project.ask_from_the_top(&["ls-files", "-z", "--cached"]);
    let list = list.ok_or("git cannot read this project")?;
    let known: BTreeSet<&str> = list.split('\0').collect();
    let mut by_tree: BTreeMap<(&str, bool), Vec<String>> = BTreeMap::new();
    for (path, way) in back.iter().filter(|(_, way)| way.was.is_some()) {
        let is_private = is_private(&project.root.join(path), known.contains(path.as_str()));
        let paths = by_tree.entry((&way.from, is_private)).or_default();
        paths.push(format!(":(top,literal){path}"));
    }
    for ((tree, is_private), paths) in by_tree {
        for some in paths.chunks(AT_ONCE) {
            project.restore(tree, some, is_private)?;
        }
    }
    Ok(())
}

/// Whether only its owner may read the file at `path`. Git does not keep that,
/// so the file says it, and where it is gone, whether git knows it.
fn is_private(path: &Path, is_known: bool) -> bool {
    let kind = fs::symlink_metadata(path).ok().filter(|k| !k.is_dir());
    kind.map_or(!is_known, |k| k.permissions().mode() & 0o004 == 0)
}

/// Removes a file, and the folders that are empty without it.
fn remove(root: &Path, path: &str) -> Result<(), String> {
    let file = root.join(path);
    fs::remove_file(&file).map_err(|e| format!("{path} cannot be removed: {e}"))?;
    let above = file.ancestors().skip(1).take_while(|at| *at != root);
    for folder in above {
        if fs::remove_dir(folder).is_err() {
            break;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests;
