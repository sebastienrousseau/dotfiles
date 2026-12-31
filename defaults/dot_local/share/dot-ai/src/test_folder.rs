// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the tests share: a folder of their own, gone when they end.

use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, UNIX_EPOCH};

/// A folder of a test's own.
pub(crate) struct Folder {
    /// Where it is.
    pub(crate) path: PathBuf,
}

impl Folder {
    pub(crate) fn new() -> Self {
        static NEXT: AtomicU32 = AtomicU32::new(0);
        let name = format!(
            "dot-ai-test-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        );
        let path = std::env::temp_dir().join(name);
        fs::create_dir_all(&path).unwrap();
        // As git names it: on macOS the way to the temporary folder is a link.
        let path = fs::canonicalize(path).unwrap();
        Self { path }
    }

    pub(crate) fn at(&self, name: &str) -> PathBuf {
        self.path.join(name)
    }

    pub(crate) fn path(&self, name: &str) -> String {
        self.at(name).to_str().unwrap().to_owned()
    }

    /// Writes a file, and the folders above it.
    pub(crate) fn write(&self, name: &str, text: impl AsRef<[u8]>) -> PathBuf {
        let path = self.at(name);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, text).unwrap();
        path
    }

    /// Writes a program that can be run at once. Another process writes it:
    /// a file that this one has open for writing is also open in whatever
    /// another test starts at that moment, and the system runs no such file.
    pub(crate) fn program(&self, name: &str, text: impl AsRef<str>) -> PathBuf {
        let path = self.at(name);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        let write = r#"printf %s "$2" >"$1" && chmod 700 "$1""#;
        let mut shell = Command::new("/bin/sh");
        shell
            .args(["-c", write, "sh"])
            .arg(&path)
            .arg(text.as_ref());
        assert!(shell.status().unwrap().success());
        path
    }
}

/// Sets when a file was last written, in seconds since 1970.
pub(crate) fn set_written(path: &Path, seconds: u64) {
    let file = File::options().append(true).open(path).unwrap();
    file.set_modified(UNIX_EPOCH + Duration::from_secs(seconds))
        .unwrap();
}

/// Where the snapshots of a project in such a folder are kept: beside it.
pub(crate) fn store_of(project: &Path) -> Option<PathBuf> {
    let is_ours = |at: &&Path| {
        let name = at.file_name().unwrap_or_default().to_string_lossy();
        name.starts_with("dot-ai-test-")
    };
    let folder = project.ancestors().find(is_ours)?;
    let name = folder.file_name()?.to_str()?;
    // A worktree beside it has the same first five parts.
    let name: Vec<_> = name.split('-').take(5).collect();
    Some(folder.with_file_name(format!("{}.store", name.join("-"))))
}

impl Drop for Folder {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
        let _ = fs::remove_dir_all(store_of(&self.path).unwrap());
    }
}
