// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Where the snapshots of a project are: in a git folder of our own, outside
//! the project, that only its owner can read and no agent can write. An agent
//! can write to the project's, and git does what that one says.

use crate::project::Project;
use std::fs;
use std::io;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, SystemTime};

const A_DAY: Duration = Duration::from_secs(24 * 60 * 60);

/// For how many days what a snapshot holds is kept.
const DAYS: u32 = 30;

/// Each file is kept to the byte, and none is given to a program. This wins
/// over all that the project's own `.gitattributes` say.
const ATTRIBUTES: &str = "* -text -ident -filter !eol !working-tree-encoding\n";

static ALL: OnceLock<PathBuf> = OnceLock::new();

/// Has the snapshots of all projects kept in `folder` from now on. The first
/// call counts.
pub fn keep_in(folder: PathBuf) {
    if folder.is_absolute() {
        let _ = ALL.set(folder);
    }
}

/// Whether `path` is a folder, and no link to one: that would lead elsewhere.
#[must_use]
pub fn is_folder(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|kind| kind.is_dir())
}

/// Where all of them are, for the project in `root`.
fn all(root: &Path) -> Option<PathBuf> {
    #[cfg(test)]
    if let Some(own) = crate::test_folder::store_of(root) {
        return Some(own);
    }
    let all = ALL.get()?;
    // A project that holds them would have them in its own snapshots.
    (!all.starts_with(root)).then(|| all.clone())
}

/// The name of the folder for `root`: its own, and a number for its path.
fn name(root: &Path) -> String {
    // FNV-1a: it is the same with each version of this program.
    let number = root.as_os_str().as_bytes().iter();
    let number = number.fold(0xcbf2_9ce4_8422_2325_u64, |number, byte| {
        (number ^ u64::from(*byte)).wrapping_mul(0x0100_0000_01b3)
    });
    let own = root.file_name().unwrap_or_default().to_string_lossy();
    let own: String = own.chars().filter(char::is_ascii_alphanumeric).collect();
    format!("{own:.40}-{number:016x}")
}

/// The store of the project in `root`, made if there is none.
#[must_use]
pub fn of(root: &Path) -> Option<PathBuf> {
    let all = all(root)?;
    let store = all.join(name(root));
    let whose = store.join("of");
    if !whose.exists() {
        make(&all, &store, root).ok()?;
    }
    (fs::read(whose).ok()? == root.as_os_str().as_bytes()).then_some(store)
}

fn make(all: &Path, store: &Path, root: &Path) -> io::Result<()> {
    let mut folders = fs::DirBuilder::new();
    folders.mode(0o700).recursive(true).create(all)?;
    fs::set_permissions(all, fs::Permissions::from_mode(0o700))?;
    for folder in ["objects", "refs", "info"] {
        folders.create(store.join(folder))?;
    }
    fs::write(store.join("HEAD"), "ref: refs/heads/none\n")?;
    fs::write(store.join("info/attributes"), ATTRIBUTES)?;
    // Last: with it, the store is whole.
    fs::write(store.join("of"), root.as_os_str().as_bytes())
}

fn is_older(path: &Path, age: Duration) -> Option<bool> {
    let changed = fs::symlink_metadata(path).ok()?.modified().ok()?;
    Some(SystemTime::now().duration_since(changed).ok()? > age)
}

/// Once a day, removes what is old from every store beside `store`.
pub fn sweep(store: &Path) {
    let all = store.parent().unwrap_or(store);
    let swept = all.join("swept");
    if is_older(&swept, A_DAY).unwrap_or(true) {
        let _ = fs::write(&swept, "");
        for store in inside(all) {
            sweep_one(&store);
        }
    }
}

fn inside(folder: &Path) -> impl Iterator<Item = PathBuf> {
    let all = fs::read_dir(folder).into_iter().flatten().flatten();
    all.map(|entry| entry.path())
}

/// Removes each object that no snapshot of the last days holds. The index goes
/// too: the next snapshot then writes all it holds anew, so that a file that
/// never changes does not get old.
fn sweep_one(store: &Path) {
    let _ = fs::remove_file(store.join("index"));
    let is_left_behind = |path: &PathBuf| is_older(path, A_DAY) == Some(true);
    for path in inside(&store.join("tmp")).filter(is_left_behind) {
        let _ = fs::remove_file(&path).or_else(|_| fs::remove_dir_all(&path));
    }
    for folder in inside(&store.join("objects")) {
        for object in inside(&folder) {
            if is_older(&object, A_DAY * DAYS) == Some(true) {
                let _ = fs::remove_file(object);
            }
        }
    }
}

/// A place of its own in `store` for a file or a folder, gone when dropped.
#[derive(Debug)]
pub struct Place(pub PathBuf);

impl Place {
    /// A new one, where nothing is yet.
    #[must_use]
    pub fn new(store: &Path) -> Self {
        static COUNT: AtomicU64 = AtomicU64::new(0);
        let count = COUNT.fetch_add(1, Ordering::Relaxed);
        let _ = fs::create_dir(store.join("tmp"));
        let since = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH);
        let time = since.unwrap_or_default().as_nanos();
        Self(store.join(format!("tmp/{}-{count}-{time}", std::process::id())))
    }
}

impl Drop for Place {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0).or_else(|_| fs::remove_dir_all(&self.0));
    }
}

/// An index of our own: which files a snapshot has, and when each was last
/// read, so that git reads again only what has changed since.
#[derive(Debug)]
pub struct Index {
    /// Where it is.
    pub place: Place,
    kept: PathBuf,
}

impl Index {
    /// A copy of the one that the last snapshot of `project` left.
    #[must_use]
    pub fn of(project: &Project) -> Self {
        sweep(&project.store);
        let kept = project.store.join("index");
        let place = Place::new(&project.store);
        // With its time: git looks again at a file changed in that moment.
        let time = fs::metadata(&kept).and_then(|about| about.modified());
        if let (Ok(time), Ok(_)) = (time, fs::copy(&kept, &place.0)) {
            let copy = fs::File::options().append(true).open(&place.0);
            if copy.and_then(|copy| copy.set_modified(time)).is_err() {
                let _ = fs::remove_file(&place.0);
            }
        }
        Self { place, kept }
    }

    /// Leaves it for the next snapshot.
    pub fn keep(self) {
        let _ = fs::rename(&self.place.0, &self.kept);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::{Folder, store_of};

    fn days_ago(path: &Path, days: u32) {
        let file = fs::File::options().append(true).open(path).unwrap();
        file.set_modified(SystemTime::now() - A_DAY * days).unwrap();
    }

    #[test]
    fn only_its_owner_can_read_a_store() {
        let folder = Folder::new();
        let all = store_of(&folder.path).unwrap();
        fs::create_dir(&all).unwrap();
        fs::set_permissions(&all, fs::Permissions::from_mode(0o755)).unwrap();
        let store = of(&folder.path).unwrap();
        assert_eq!(of(&folder.path), Some(store.clone()), "the same again");
        assert!(!store.starts_with(&folder.path));
        for path in [&all, &store, &store.join("objects")] {
            let mode = fs::metadata(path).unwrap().permissions().mode();
            assert_eq!(mode & 0o777, 0o700, "{}", path.display());
        }
    }

    #[test]
    fn each_project_has_a_store_of_its_own() {
        let folder = Folder::new();
        let [one, two] = ["a b", "ab"].map(|name| of(&folder.at(name)).unwrap());
        assert_ne!(one, two);
        // Another name for the same path would lose what is kept.
        let same = name(Path::new("/a/my project"));
        assert_eq!(same, "myproject-9dbee6bed495365d");
        fs::write(one.join("of"), "another").unwrap();
        assert_eq!(of(&folder.at("a b")), None);
    }

    #[test]
    fn there_is_none_before_it_is_said_where() {
        assert_eq!(of(Path::new("/no/project")), None);
        keep_in(PathBuf::from("not/absolute"));
        assert_eq!(of(Path::new("/no/project")), None);
        let folder = Folder::new();
        keep_in(folder.at("all"));
        let store = of(Path::new("/no/project")).unwrap();
        assert_eq!(store.parent(), Some(folder.at("all").as_path()));
        assert_eq!(of(Path::new("/")), None, "it would hold its own copies");
    }

    #[test]
    fn what_is_old_goes_once_a_day() {
        let folder = Folder::new();
        let store = of(&folder.path).unwrap();
        sweep(&store);
        let put = |name: &str| {
            let path = store.join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(&path, "").unwrap();
            path
        };
        let new = [put("objects/ab/new"), put("tmp/new")];
        let old = [put("objects/ab/old"), put("tmp/old"), put("index")];
        days_ago(&new[0], DAYS - 1);
        days_ago(&old[0], DAYS + 1);
        days_ago(&old[1], 2);
        sweep(&store);
        assert!(old.iter().all(|path| path.exists()), "it was swept today");
        let swept = store.parent().unwrap().join("swept");
        days_ago(&swept, 2);
        sweep(&store);
        assert!(new.iter().all(|path| path.exists()));
        assert!(!old.iter().any(|path| path.exists()));
        assert_eq!(is_older(&swept, A_DAY), Some(false));
        assert_eq!(A_DAY.as_secs(), 86_400);
    }

    #[test]
    fn a_place_goes_with_all_in_it() {
        let folder = Folder::new();
        for is_folder in [true, false] {
            let place = Place::new(&folder.path);
            let path = place.0.clone();
            if is_folder {
                fs::create_dir(&path).unwrap();
                fs::write(path.join("x"), "").unwrap();
            } else {
                fs::write(&path, "").unwrap();
            }
            drop(place);
            assert!(!path.exists());
        }
    }
}
