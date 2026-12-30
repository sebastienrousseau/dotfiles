// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Where the paths lead that an agent names.

use std::fs;
use std::path::{Component, Path, PathBuf};

/// Whether `path` is not one of the project's own files: outside `folder`, or
/// in git's, where a change can make git run a program. An agent may take `..`
/// as it is written or as the system does, behind a link: neither may leave.
pub(super) fn is_outside(folder: &str, path: &str) -> bool {
    let path = path.strip_prefix("file://").unwrap_or(path);
    if path.starts_with('~') {
        return true;
    }
    let folder = Path::new(folder);
    let real = fs::canonicalize(folder).unwrap_or_else(|_| folder.to_owned());
    let whole = folder.join(path);
    let is_own = |place: PathBuf| {
        let inside = place.strip_prefix(folder).or(place.strip_prefix(&real));
        inside.is_ok_and(|inside| !is_of_git(inside))
    };
    !is_own(as_written(&whole)) || !followed(&whole).is_some_and(is_own)
}

fn is_of_git(path: &Path) -> bool {
    let mut parts = path.components();
    parts.any(|part| part.as_os_str().eq_ignore_ascii_case(".git"))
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
