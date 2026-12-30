// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the screen has to know of this computer: folders, agents, skills.

use crate::environment::Environment;
use crate::roster::Tool;
use crate::screen::{Agent, World};
use crate::threads::Store;
use std::collections::BTreeSet;

use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

/// The time, in seconds since 1970.
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// The world as `environment` says it is. `roster` is every tool there can be;
/// the agents among them that are installed are offered.
#[must_use]
pub fn world(environment: &Environment, folder: PathBuf, roster: &[Tool]) -> World {
    let home = PathBuf::from(environment.variable("HOME").unwrap_or_default());
    // As the specification says, a path that is not absolute does not count.
    let base = |name: &str, or: &str| {
        environment
            .variable(name)
            .map(PathBuf::from)
            .filter(|p| p.is_absolute())
            .unwrap_or_else(|| home.join(or))
    };
    let agents = roster
        .iter()
        .filter(|t| t.is_agent && environment.program(t.bin).is_ok());
    let agent = |t: &Tool| Agent {
        name: t.name.to_owned(),
        title: t.title.to_owned(),
    };
    let config = base("XDG_CONFIG_HOME", ".config");
    World {
        program: "dot".to_owned(),
        store: Store::new(base("XDG_STATE_HOME", ".local/state").join("dot-ai/threads")),
        agents: agents.map(agent).collect(),
        skills: skills(&home),
        editor: ["VISUAL", "EDITOR"]
            .into_iter()
            .filter_map(|name| environment.variable(name))
            .find(|editor| !editor.trim().is_empty())
            .unwrap_or("vi")
            .to_owned(),
        palette: std::fs::read_to_string(config.join("dotfiles/palette.env")).unwrap_or_default(),
        plain: environment.variable("NO_COLOR").is_some(),
        still: environment.variable("DOTFILES_NO_MOTION") == Some("1"),
        stays_in: crate::stay::stays_in(environment),
        login: login(environment, &home),
        folder,
        now,
    }
}

/// The person's name, and `dot` as SSH finds it: a shell that only runs one
/// command may not have `~/.local/bin` in its path.
fn login(environment: &Environment, home: &Path) -> (String, String) {
    let user = environment.variable("USER").unwrap_or("you");
    let own = ".local/bin/dot";
    let dot = if home.join(own).exists() { own } else { "dot" };
    (user.to_owned(), dot.to_owned())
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
    use crate::roster;
    use crate::test_folder::Folder;
    use std::fs;
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn only_what_is_installed_is_offered() {
        let folder = Folder::new();
        let home = folder.path.clone();
        fs::create_dir_all(home.join("bin")).unwrap();
        for (name, mode) in [("cn", 0o755), ("corralctl", 0o755), ("codex", 0o644)] {
            let file = folder.write(&format!("bin/{name}"), "");
            fs::set_permissions(file, fs::Permissions::from_mode(mode)).unwrap();
        }
        for skill in [".claude/skills/b", ".agents/skills/a", ".codex/skills/b"] {
            fs::create_dir_all(home.join(skill)).unwrap();
            fs::write(home.join(skill).join("SKILL.md"), "").unwrap();
        }
        fs::create_dir_all(home.join(".claude/skills/empty")).unwrap();
        let environment = Environment::fixed(
            &[
                ("HOME", home.to_str().unwrap()),
                ("PATH", home.join("bin").to_str().unwrap()),
                ("XDG_STATE_HOME", "not/absolute"),
                ("NO_COLOR", "1"),
                ("VISUAL", ""),
                ("EDITOR", "nvim -p"),
                ("DOTFILES_NO_MOTION", "1"),
            ],
            "box",
            std::time::UNIX_EPOCH,
        );
        // `corralctl` is no agent; `codex` cannot be run.
        let world = world(&environment, home.clone(), roster::TOOLS);
        assert_eq!(
            world.agents,
            [Agent {
                name: "continue".into(),
                title: "Continue CLI".into()
            }]
        );
        assert_eq!(world.skills, ["a", "b"]);
        assert_eq!(world.editor, "nvim -p");
        assert!(world.plain && world.still && world.palette.is_empty());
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
