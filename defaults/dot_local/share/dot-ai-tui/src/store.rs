// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Where the snapshots of a project are: beside its objects, in a folder that
//! only its owner can read, since a file such as `.env` is among them.

use std::fs;
use std::os::unix::fs::DirBuilderExt;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};

const A_DAY: Duration = Duration::from_secs(24 * 60 * 60);

/// For how many days what a snapshot holds is kept.
const DAYS: u32 = 30;

/// Whether `path` is a folder, and no link to one: that would lead elsewhere.
#[must_use]
pub fn is_folder(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|kind| kind.is_dir())
}

fn at(common: &Path) -> PathBuf {
    common.join("dot-ai/objects")
}

/// The store of the repository `common`, if it has one.
#[must_use]
pub fn of(common: &Path) -> Option<PathBuf> {
    let store = at(common);
    (is_folder(&common.join("dot-ai")) && is_folder(&store)).then_some(store)
}

/// Makes sure that it has one, and removes what is old, once a day.
#[must_use]
pub fn prepare(common: &Path) -> Option<()> {
    for folder in [common.join("dot-ai"), at(common)] {
        // It may be there.
        let _ = fs::DirBuilder::new().mode(0o700).create(folder);
    }
    let store = of(common)?;
    let swept = common.join("dot-ai/swept");
    if is_older(&swept, A_DAY).unwrap_or(true) {
        // Removed first: it could be a link by now, and is not written through.
        let _ = fs::remove_file(&swept);
        let _ = fs::File::create_new(&swept);
        sweep(&store);
    }
    Some(())
}

fn is_older(path: &Path, age: Duration) -> Option<bool> {
    let changed = fs::symlink_metadata(path).ok()?.modified().ok()?;
    Some(SystemTime::now().duration_since(changed).ok()? > age)
}

/// Removes each object of `store` that no snapshot of the last days holds: git
/// makes one new whenever a snapshot has it again.
fn sweep(store: &Path) {
    let folders = fs::read_dir(store).into_iter().flatten().flatten();
    for folder in folders.map(|f| f.path()).filter(|f| is_folder(f)) {
        for object in fs::read_dir(folder).into_iter().flatten().flatten() {
            if is_older(&object.path(), A_DAY * DAYS) == Some(true) {
                let _ = fs::remove_file(object.path());
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;
    use std::os::unix::fs::{PermissionsExt, symlink};

    fn days_ago(path: &Path, days: u32) {
        let file = fs::File::options().append(true).open(path).unwrap();
        file.set_modified(SystemTime::now() - A_DAY * days).unwrap();
    }

    #[test]
    fn only_its_owner_can_read_a_store() {
        let folder = Folder::new();
        assert_eq!(of(&folder.path), None);
        prepare(&folder.path).unwrap();
        assert_eq!(of(&folder.path), Some(folder.at("dot-ai/objects")));
        for name in ["dot-ai", "dot-ai/objects"] {
            let mode = fs::metadata(folder.at(name)).unwrap().permissions().mode();
            assert_eq!(mode & 0o777, 0o700, "{name}");
        }
    }

    #[test]
    fn a_link_is_no_store() {
        for name in ["dot-ai", "dot-ai/objects"] {
            let (folder, elsewhere) = (Folder::new(), Folder::new());
            fs::create_dir(elsewhere.at("objects")).unwrap();
            if name != "dot-ai" {
                fs::create_dir(folder.at("dot-ai")).unwrap();
            }
            symlink(&elsewhere.path, folder.at(name)).unwrap();
            assert_eq!(prepare(&folder.path), None, "{name}");
        }
    }

    #[test]
    fn what_is_old_goes_once_a_day() {
        let folder = Folder::new();
        prepare(&folder.path).unwrap();
        let [new, old] =
            ["new", "old"].map(|n| folder.write(&format!("dot-ai/objects/ab/{n}"), ""));
        days_ago(&new, DAYS - 1);
        days_ago(&old, DAYS + 1);
        prepare(&folder.path).unwrap();
        assert!(old.exists(), "it was swept today");
        days_ago(&folder.at("dot-ai/swept"), 2);
        prepare(&folder.path).unwrap();
        assert_eq!((new.exists(), old.exists()), (true, false));
        assert_eq!(is_older(&folder.at("dot-ai/swept"), A_DAY), Some(false));
    }
}
