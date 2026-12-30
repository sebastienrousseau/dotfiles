// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Where the paths lead that an agent names.

use super::change::names_a_file;
use crate::json::Value;
use std::fs;
use std::path::{Component, Path, PathBuf};

/// Whether a call that names `paths` may touch more than the project's own
/// files. One that names no file may.
pub(super) fn leave(folder: &str, paths: &[&str]) -> bool {
    paths.is_empty() || paths.iter().any(|path| is_outside(folder, path))
}

/// The files that `given` names, wherever in it.
pub(super) fn named(given: &Value) -> Vec<&str> {
    let mut paths = Vec::new();
    add_paths(given, false, &mut paths);
    paths.retain(|path| !path.is_empty());
    paths
}

/// Adds the texts in `value` that stand under a name for a file; `is_named`,
/// when the value itself does.
fn add_paths<'a>(value: &'a Value, is_named: bool, paths: &mut Vec<&'a str>) {
    if is_named {
        paths.push(value.as_str());
    }
    for item in value.items() {
        add_paths(item, is_named, paths);
    }
    for (key, value) in value.members() {
        add_paths(value, names_a_file(key), paths);
    }
}

/// Whether `path` is not one of the project's own files: outside `folder`, or
/// hidden. A change in `.git`, `.claude` or `.envrc` can make a program run
/// later. An agent may take `..` as it is written or as the system does, behind
/// a link: neither may leave.
fn is_outside(folder: &str, path: &str) -> bool {
    let path = path.strip_prefix("file://").unwrap_or(path);
    if path.starts_with('~') {
        return true;
    }
    let folder = Path::new(folder);
    let real = fs::canonicalize(folder).unwrap_or_else(|_| folder.to_owned());
    let whole = folder.join(path);
    let is_own = |place: PathBuf| {
        let inside = place.strip_prefix(folder).or(place.strip_prefix(&real));
        inside.is_ok_and(|inside| !is_hidden(inside))
    };
    !is_own(as_written(&whole)) || !followed(&whole).is_some_and(is_own)
}

fn is_hidden(path: &Path) -> bool {
    let mut parts = path.components();
    parts.any(|part| part.as_os_str().as_encoded_bytes().starts_with(b"."))
}

/// `path` without its `..`, and without a look at what is there.
fn as_written(path: &Path) -> PathBuf {
    path.components().fold(PathBuf::new(), step)
}

fn step(mut place: PathBuf, part: Component) -> PathBuf {
    if part == Component::ParentDir {
        place.pop();
    } else {
        place.push(part);
    }
    place
}

/// Where `path` leads once each link in it is followed, as far as there is
/// something; `None` for a link that leads nowhere yet.
fn followed(path: &Path) -> Option<PathBuf> {
    path.components().try_fold(PathBuf::new(), |place, part| {
        let place = step(place, part);
        match fs::canonicalize(&place) {
            Ok(real) => Some(real),
            Err(_) => fs::symlink_metadata(&place).is_err().then_some(place),
        }
    })
}
