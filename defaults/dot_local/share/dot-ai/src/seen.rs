// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a snapshot has of a project: each file that git does not ignore, and
//! the small ones that it does, such as `.env`, since an agent can change them
//! too. What is left out, such as a folder of packages, is named, so that
//! nobody takes a file that was not looked at for one that was made or removed.

use crate::project::Project;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::path::Path;

/// The largest file that is kept although git ignores it, in bytes.
const LARGEST: u64 = 1 << 20;

/// The most that is kept in all of what git ignores: files, and bytes.
const MOST: (usize, u64) = (500, 16 << 20);

/// The most files of a folder that is ignored as a whole. One with more is
/// made by a program, which can make it again.
const IN_A_FOLDER: usize = 100;

/// The largest of the other files that is kept.
const LARGEST_OF_ALL: u64 = 100 << 20;

/// The most that is kept in all of files that are not small, such as videos:
/// each snapshot holds them whole.
const MOST_LARGE: u64 = 1 << 30;

/// What a snapshot has seen.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Seen {
    /// The files it keeps.
    pub kept: Vec<String>,
    /// The files it does not, and the folders, which end in `/`.
    pub left_out: Vec<String>,
    /// Files it keeps in a folder that is left out.
    pub besides: Vec<String>,
    /// The files it keeps that others cannot read.
    pub private: Vec<String>,
}

impl Seen {
    /// What there is in `project`; `None` when git does not say.
    #[must_use]
    pub fn of(project: &Project) -> Option<Self> {
        let mut seen = Self::default();
        let mut large = MOST_LARGE;
        let tracked = project.kept_though_ignored();
        for entry in project.list(&[])?.iter().chain(&tracked) {
            seen.add_one(&project.root, entry, &mut large);
        }
        let mut space = MOST;
        for entry in project.list(&["--ignored", "--directory"])? {
            if !tracked.contains(&entry) {
                seen.add(&project.root, &entry, &mut space);
            }
        }
        let is_beside = |path: &&String| is_in(&seen.left_out, path);
        seen.besides = tracked.iter().filter(is_beside).cloned().collect();
        let is_private = |path: &&String| is_private(&project.root.join(path));
        seen.private = seen.kept.iter().filter(is_private).cloned().collect();
        Some(seen)
    }

    /// Adds a file that git does not ignore. A folder that it names has a
    /// repository of its own, with a history of its own.
    fn add_one(&mut self, root: &Path, entry: &str, large: &mut u64) {
        let file = Some(entry).filter(|e| !e.ends_with('/'));
        let size = file.and_then(|file| size(&root.join(file), LARGEST_OF_ALL));
        let left = size.and_then(|size| match size {
            ..=LARGEST => Some(*large),
            _ => large.checked_sub(size),
        });
        let to = if let Some(left) = left {
            *large = left;
            &mut self.kept
        } else {
            &mut self.left_out
        };
        to.push(entry.to_owned());
    }

    /// Adds what git ignores at `entry` if there is room for all of it.
    fn add(&mut self, root: &Path, entry: &str, space: &mut (usize, u64)) {
        let mut files = Vec::new();
        let size = if entry.ends_with('/') {
            folder(root, entry, &mut files)
        } else {
            files.push(entry.to_owned());
            size(&root.join(entry), LARGEST)
        };
        let left = size.and_then(|size| {
            let count = space.0.checked_sub(files.len())?;
            Some((count, space.1.checked_sub(size)?))
        });
        if let Some(left) = left {
            *space = left;
            self.kept.append(&mut files);
        } else {
            self.left_out.push(entry.to_owned());
        }
    }

    /// Whether the snapshot says nothing of `path`: nobody knows whether it was
    /// made, changed or removed.
    #[must_use]
    pub fn leaves_out(&self, path: &str) -> bool {
        is_in(&self.left_out, path) && !self.besides.iter().any(|kept| kept == path)
    }

    /// What is noted with a snapshot, a line each.
    #[must_use]
    pub fn to_text(&self) -> String {
        let mut text = String::new();
        for (sign, paths) in [
            ('-', &self.left_out),
            ('+', &self.besides),
            ('=', &self.private),
        ] {
            for path in paths {
                let path = path.replace('\\', "\\\\").replace('\n', "\\n");
                text.extend([&format!("{sign}{path}"), "\n"]);
            }
        }
        text
    }

    /// The same, from a text that [`Self::to_text`] made. The files that are
    /// kept are in the tree.
    #[must_use]
    pub fn of_text(text: &str) -> Self {
        let mut seen = Self::default();
        for line in text.split('\n') {
            let mut signs = line.chars();
            let to = match signs.next() {
                Some('-') => &mut seen.left_out,
                Some('+') => &mut seen.besides,
                Some('=') => &mut seen.private,
                _ => continue,
            };
            let parts = signs.as_str().split("\\\\");
            let parts: Vec<_> = parts.map(|part| part.replace("\\n", "\n")).collect();
            to.push(parts.join("\\"));
        }
        seen
    }
}

/// Whether there is a file at `path` that others cannot read.
#[must_use]
pub fn is_private(path: &Path) -> bool {
    let kind = fs::symlink_metadata(path);
    kind.is_ok_and(|kind| kind.is_file() && kind.permissions().mode() & 0o004 == 0)
}

/// Adds the files below `entry`, and gives their size; `None` when they are
/// not to be kept.
fn folder(root: &Path, entry: &str, files: &mut Vec<String>) -> Option<u64> {
    let mut all = 0;
    for inner in fs::read_dir(root.join(entry)).ok()? {
        let inner = inner.ok()?;
        let name = inner.file_name().into_string().ok()?;
        // A repository in it has a history of its own.
        if name == ".git" || files.len() == IN_A_FOLDER {
            return None;
        }
        let path = format!("{entry}{name}");
        if inner.file_type().ok()?.is_dir() {
            all += folder(root, &format!("{path}/"), files)?;
        } else {
            all += size(&inner.path(), LARGEST)?;
            files.push(path);
        }
    }
    Some(all)
}

/// The size of a file that can be kept: a link, or a file of at most `most`
/// bytes that can be read.
fn size(path: &Path, most: u64) -> Option<u64> {
    let kind = fs::symlink_metadata(path).ok()?;
    let is_readable = || !is_private(path) || fs::File::open(path).is_ok();
    let can_be = kind.is_file() && kind.len() <= most && is_readable();
    (kind.is_symlink() || can_be).then_some(kind.len())
}

/// Whether `path` is one of `list`, or in a folder of it. Git names a
/// repository in the project as it does a file.
fn is_in(list: &[String], path: &str) -> bool {
    let is_below = |rest: &str| rest.is_empty() || rest.starts_with('/');
    list.iter().any(|entry| match entry.strip_suffix('/') {
        Some(folder) => path.strip_prefix(folder).is_some_and(is_below),
        None => path == entry,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;
    use std::os::unix::fs::PermissionsExt;
    use std::os::unix::net::UnixListener;

    #[test]
    fn a_folder_counts_with_all_below_it() {
        let folder = Folder::new();
        folder.write("d/x", "12345");
        folder.write("d/e/y", "12345");
        folder.write("d/e/z", "12345");
        for (bytes, is_kept) in [(14, false), (15, true)] {
            let (mut found, mut space) = (Seen::default(), (3, bytes));
            found.add(&folder.path, "d/", &mut space);
            assert_eq!(found.left_out.is_empty(), is_kept, "{bytes}");
            assert_eq!(space, if is_kept { (0, 0) } else { (3, bytes) });
        }
        let (mut found, mut space) = (Seen::default(), (2, 99));
        found.add(&folder.path, "d/", &mut space);
        assert_eq!(found.left_out, ["d/"], "too many files");
    }

    #[test]
    fn only_a_small_file_or_a_link_can_be_kept() {
        let folder = Folder::new();
        let file = folder.write("a", "12");
        assert_eq!((size(&file, 2), size(&file, 1)), (Some(2), None));
        let _open = UnixListener::bind(folder.at("s")).unwrap();
        assert_eq!(size(&folder.at("s"), 2), None, "nothing is read from it");
        assert_eq!(size(&folder.at("none"), 2), None);
        // One that is the person's own is kept, where it can be read.
        for mode in [0o600, 0o000] {
            fs::set_permissions(&file, fs::Permissions::from_mode(mode)).unwrap();
            let is_kept = size(&file, 2).is_some();
            assert_eq!(is_kept, fs::File::open(&file).is_ok(), "{mode:o}");
        }
    }

    #[test]
    fn large_files_are_kept_while_there_is_room() {
        let folder = Folder::new();
        for name in ["one", "two"] {
            let file = fs::File::create(folder.at(name)).unwrap();
            file.set_len(LARGEST + 1).unwrap();
        }
        folder.write("small", "x");
        let (mut seen, mut large) = (Seen::default(), LARGEST + 1);
        for entry in ["one", "two", "small", "inner/", "none"] {
            seen.add_one(&folder.path, entry, &mut large);
        }
        assert_eq!(seen.kept, ["one", "small"]);
        assert_eq!(seen.left_out, ["two", "inner/", "none"]);
        assert_eq!(large, 0);
    }

    #[test]
    fn what_is_noted_is_read_as_it_was_written() {
        let odd = ["a b", "new\nline/", "\\n", "\\\\\n\\", "é", "x\r", "-"];
        let paths = |from: usize| odd[from..].iter().map(|&p| p.to_owned()).collect();
        let seen = Seen {
            kept: Vec::new(),
            left_out: paths(0),
            besides: paths(1),
            private: paths(2),
        };
        assert_eq!(Seen::of_text(&seen.to_text()), seen);
        assert_eq!(Seen::of_text("\n"), Seen::default());
    }

    #[test]
    fn a_folder_is_left_out_with_all_in_it_and_nothing_beside_it() {
        let seen = Seen {
            left_out: vec!["target/".to_owned(), "big.log".to_owned()],
            besides: vec!["target/kept".to_owned()],
            ..Seen::default()
        };
        for (path, is_out) in [
            ("target/a/b", true),
            ("target", true),
            ("target/kept", false),
            ("targets/a", false),
            ("big.log", true),
            ("big.log.1", false),
        ] {
            assert_eq!(seen.leaves_out(path), is_out, "{path}");
        }
    }
}
