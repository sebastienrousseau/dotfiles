// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The files of a project that git ignores, such as `.env`: an agent can
//! change them too. Small ones are kept beside the others. What is left out,
//! such as a folder of packages, is named, so that nobody takes a file that
//! was not looked at for one that was made or removed.

use crate::project::Project;
use std::fs;
use std::path::Path;

/// The largest file that is kept, in bytes.
const LARGEST: u64 = 1 << 20;

/// The most that is kept in all: files, and bytes.
const MOST: (usize, u64) = (500, 16 << 20);

/// The most files of a folder that is ignored as a whole. One with more is
/// made by a program, which can make it again.
const IN_A_FOLDER: usize = 100;

/// What a snapshot holds of the files that git ignores.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Ignored {
    /// The files it keeps.
    pub kept: Vec<String>,
    /// The files it does not, and the folders, which end in `/`.
    pub left_out: Vec<String>,
}

impl Ignored {
    /// Those of `project`; `None` when git does not say.
    #[must_use]
    pub fn of(project: &Project) -> Option<Self> {
        let words = [
            "ls-files",
            "-z",
            "--others",
            "--ignored",
            "--exclude-standard",
            "--directory",
            "--",
            ":/",
        ];
        let list = project.ask_from_the_top(&words)?;
        let mut found = Self::default();
        let mut space = MOST;
        for entry in list.split('\0').filter(|e| !e.is_empty()) {
            found.add(&project.root, entry, &mut space);
        }
        Some(found)
    }

    /// Adds `entry` if there is room for all of it.
    fn add(&mut self, root: &Path, entry: &str, space: &mut (usize, u64)) {
        let mut files = Vec::new();
        let size = if entry.ends_with('/') {
            folder(root, entry, &mut files)
        } else {
            files.push(entry.to_owned());
            size(&root.join(entry))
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
            all += size(&inner.path())?;
            files.push(path);
        }
    }
    Some(all)
}

/// The size of a file that can be kept: a link, or a small file that can be
/// read.
fn size(path: &Path) -> Option<u64> {
    let kind = fs::symlink_metadata(path).ok()?;
    let is_readable = || kind.is_file() && fs::File::open(path).is_ok();
    (kind.is_symlink() || (kind.len() <= LARGEST && is_readable())).then_some(kind.len())
}

/// Whether `path` is one of `left_out`, or in one. Git names a repository in
/// the project as it does a file.
#[must_use]
pub fn is_left_out(left_out: &[String], path: &str) -> bool {
    let is_in = |rest: &str| rest.is_empty() || rest.starts_with('/');
    left_out.iter().any(|out| match out.strip_suffix('/') {
        Some(folder) => path.strip_prefix(folder).is_some_and(is_in),
        None => path == out,
    })
}

/// `paths` as text, a line each.
#[must_use]
pub fn to_text(paths: &[String]) -> String {
    let line = |path: &String| path.replace('\\', "\\\\").replace('\n', "\\n") + "\n";
    paths.iter().map(line).collect()
}

/// The paths of a text that [`to_text`] made.
#[must_use]
pub fn of_text(text: &str) -> Vec<String> {
    let path = |line: &str| {
        let parts = line.split("\\\\").map(|part| part.replace("\\n", "\n"));
        parts.collect::<Vec<_>>().join("\\")
    };
    text.lines().map(path).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;
    use std::os::unix::net::UnixListener;

    #[test]
    fn a_folder_counts_with_all_below_it() {
        let folder = Folder::new();
        folder.write("d/x", "12345");
        folder.write("d/e/y", "12345");
        folder.write("d/e/z", "12345");
        for (bytes, is_kept) in [(14, false), (15, true)] {
            let (mut found, mut space) = (Ignored::default(), (3, bytes));
            found.add(&folder.path, "d/", &mut space);
            assert_eq!(found.left_out.is_empty(), is_kept, "{bytes}");
            assert_eq!(space, if is_kept { (0, 0) } else { (3, bytes) });
        }
        let (mut found, mut space) = (Ignored::default(), (2, 99));
        found.add(&folder.path, "d/", &mut space);
        assert_eq!(found.left_out, ["d/"], "too many files");
    }

    #[test]
    fn only_a_small_file_or_a_link_can_be_kept() {
        let folder = Folder::new();
        assert_eq!(size(&folder.write("a", "12")), Some(2));
        let _open = UnixListener::bind(folder.at("s")).unwrap();
        assert_eq!(size(&folder.at("s")), None, "nothing is read from it");
        assert_eq!(size(&folder.at("none")), None);
    }

    #[test]
    fn a_list_of_paths_is_read_as_it_was_written() {
        let paths = ["a b", "new\nline/", "\\n", "\\\\\n\\", "é"].map(str::to_owned);
        assert_eq!(of_text(&to_text(&paths)), paths);
        assert_eq!(of_text(""), Vec::<String>::new());
    }

    #[test]
    fn a_folder_is_left_out_with_all_in_it_and_nothing_beside_it() {
        let out = ["target/".to_owned(), "big.log".to_owned()];
        for (path, is_out) in [
            ("target/a/b", true),
            ("target", true),
            ("targets/a", false),
            ("big.log", true),
            ("big.log.1", false),
        ] {
            assert_eq!(is_left_out(&out, path), is_out, "{path}");
        }
    }
}
