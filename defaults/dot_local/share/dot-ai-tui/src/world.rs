// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the screen has to know of this computer: folders, agents, skills.

use crate::screen::{Agent, World};
use crate::threads::Store;
use std::collections::BTreeSet;
use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

/// The time, in seconds since 1970.
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// The world as the variables `env` gives say it is. `roster` is every agent
/// there can be: its name, its program and what the person reads.
#[must_use]
pub fn world(
    env: impl Fn(&str) -> Option<OsString>,
    folder: PathBuf,
    roster: &[(&str, &str, &str)],
) -> World {
    let set = |name: &str| env(name).filter(|v| !v.is_empty());
    let home = PathBuf::from(set("HOME").unwrap_or_default());
    // As the specification says, a path that is not absolute does not count.
    let base = |name: &str, or: &str| {
        set(name)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .unwrap_or_else(|| home.join(or))
    };
    let path = set("PATH").unwrap_or_default();
    let places: Vec<PathBuf> = std::env::split_paths(&path).collect();
    let here = |bin: &str| places.iter().any(|p| p.join(bin).is_file());
    let agents = roster.iter().filter(|(_, bin, _)| here(bin));
    let agent = |(name, _, title): &(&str, &str, &str)| Agent {
        name: (*name).to_owned(),
        title: (*title).to_owned(),
    };
    let config = base("XDG_CONFIG_HOME", ".config");
    World {
        program: "dot".to_owned(),
        store: Store::new(base("XDG_STATE_HOME", ".local/state").join("dot-ai/threads")),
        agents: agents.map(agent).collect(),
        skills: skills(&home),
        palette: std::fs::read_to_string(config.join("dotfiles/palette.env")).unwrap_or_default(),
        plain: set("NO_COLOR").is_some(),
        folder,
        now,
    }
}

/// The names of the person's skills: the folders that hold a `SKILL.md`.
fn skills(home: &Path) -> Vec<String> {
    let mut names = BTreeSet::new();
    for place in [".claude/skills", ".codex/skills", ".agents/skills"] {
        for entry in std::fs::read_dir(home.join(place))
            .into_iter()
            .flatten()
            .flatten()
        {
            if entry.path().join("SKILL.md").is_file() {
                names.insert(entry.file_name().to_string_lossy().into_owned());
            }
        }
    }
    names.into_iter().collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testing::Folder;
    use std::fs;

    #[test]
    fn only_what_is_installed_is_offered() {
        let folder = Folder::new();
        let home = folder.path.clone();
        fs::create_dir_all(home.join("bin")).unwrap();
        fs::write(home.join("bin/cn"), "").unwrap();
        for skill in [".claude/skills/b", ".agents/skills/a", ".codex/skills/b"] {
            fs::create_dir_all(home.join(skill)).unwrap();
            fs::write(home.join(skill).join("SKILL.md"), "").unwrap();
        }
        fs::create_dir_all(home.join(".claude/skills/empty")).unwrap();
        let env = |name: &str| match name {
            "HOME" => Some(home.clone().into_os_string()),
            "PATH" => Some(home.join("bin").into_os_string()),
            "XDG_STATE_HOME" => Some("not/absolute".into()),
            "NO_COLOR" => Some("1".into()),
            _ => None,
        };
        let roster = [
            ("claude", "claude", "Claude Code"),
            ("continue", "cn", "Continue CLI"),
        ];
        let world = world(env, home.clone(), &roster);
        assert_eq!(
            world.agents,
            [Agent {
                name: "continue".into(),
                title: "Continue CLI".into()
            }]
        );
        assert_eq!(world.skills, ["a", "b"]);
        assert!(world.plain && world.palette.is_empty());
        let head = crate::threads::Head {
            id: "t".into(),
            agent: "x".into(),
            ..Default::default()
        };
        world.store.save(&head).unwrap();
        assert!(home.join(".local/state/dot-ai/threads/t.json").is_file());
        assert!((world.now)() > 1_700_000_000);
    }
}
