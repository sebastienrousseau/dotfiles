// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! A project's repository without its settings and hooks: a folder of links to
//! its branches and objects, with settings of our own. Git can make a branch
//! and a worktree there, and nothing that an agent wrote says how.

use crate::git::{answer, command};
use crate::project::{Project, is_file};
use crate::store::Place;
use std::fs;
use std::io;
use std::os::unix::fs::symlink;
use std::path::Path;
use std::process::Command;

/// What a repository consists of, beside its settings.
const PARTS: [&str; 7] = [
    "objects",
    "refs",
    "packed-refs",
    "reftable",
    "logs",
    "shallow",
    "worktrees",
];

/// How a repository keeps things: git cannot read one without knowing it.
const KINDS: [&str; 2] = ["objectformat", "refstorage"];

/// The view, gone when it is dropped.
struct View<'a> {
    project: &'a Project,
    place: Place,
}

/// What `common` says of `kind`, if it is a plain word.
pub(crate) fn kind(common: &Path, kind: &str) -> Option<String> {
    let settings = Some(common.join("config")).filter(|file| is_file(file))?;
    let mut git = command(Path::new("/"), false);
    git.args(["config", "--no-includes", "--file"]);
    git.arg(settings);
    let said = answer(git.args(["--get", &format!("extensions.{kind}")])).ok()?;
    let word = String::from_utf8(said).ok()?.trim_end().to_owned();
    word.bytes()
        .all(|b| b.is_ascii_alphanumeric())
        .then_some(word)
}

impl<'a> View<'a> {
    fn of(project: &'a Project) -> io::Result<Self> {
        let place = Place::new(&project.store);
        fs::create_dir(&place.0)?;
        let view = Self { project, place };
        let (at, common) = (&view.place.0, &project.common);
        let _ = fs::create_dir(common.join("worktrees"));
        for part in PARTS {
            let real = common.join(part);
            // A link of the project's could lead anywhere.
            if fs::symlink_metadata(&real).is_ok_and(|kind| !kind.is_symlink()) {
                symlink(&real, at.join(part))?;
            }
        }
        let head = Some(project.git.join("HEAD")).filter(|file| is_file(file));
        fs::write(at.join("HEAD"), fs::read(head.unwrap_or_default())?)?;
        let kinds = KINDS.map(|name| (name, kind(common, name)));
        let mut settings = "[core]\n\trepositoryformatversion = 1\n[extensions]\n".to_owned();
        for (name, word) in kinds {
            settings.extend(word.map(|word| format!("\t{name} = {word}\n")));
        }
        fs::write(at.join("config"), settings)?;
        Ok(view)
    }

    fn command(&self) -> Command {
        let mut command = command(&self.project.root, false);
        command
            .env("GIT_DIR", &self.place.0)
            // Also for what git starts in a worktree, which would look for
            // the settings beside the real one.
            .env("GIT_COMMON_DIR", &self.place.0);
        command
    }
}

/// The branch `project` is on.
pub(crate) fn branch(project: &Project) -> Option<String> {
    let view = View::of(project).ok()?;
    let mut git = view.command();
    let said = answer(git.args(["symbolic-ref", "--short", "-q", "HEAD"])).ok()?;
    Some(String::from_utf8(said).ok()?.trim_end().to_owned())
}

/// Makes a worktree of `project` at `path` on a new branch.
///
/// # Errors
///
/// What git says when it cannot be made.
pub(crate) fn add_worktree(project: &Project, path: &Path, branch: &str) -> Result<(), String> {
    let view = View::of(project).map_err(|error| error.to_string())?;
    let mut git = view.command();
    git.args(["worktree", "add", "-b", branch]).arg(path);
    answer(&mut git)?;
    // It says where the view was, which is about to go.
    let entry = path.join(".git");
    let lead = fs::read_to_string(&entry).map_err(|error| error.to_string())?;
    let name = Path::new(lead.trim_end()).file_name().unwrap_or_default();
    let real = project.common.join("worktrees").join(name);
    let lead = format!("gitdir: {}\n", real.display());
    fs::write(&entry, lead).map_err(|error| error.to_string())
}
