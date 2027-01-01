// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What the screen has to know of this computer: folders, agents, skills.

use crate::beonux;
use crate::environment::Environment;
use crate::process::{Process, Signal};
use crate::roster::Tool;
use crate::screen::theme::BEONUX;
use crate::screen::{Agent, World};
use crate::threads::Store;
use std::collections::BTreeSet;
use std::fs::File;
use std::io::Read as _;
use std::path::{Path, PathBuf};
use std::sync::mpsc::channel;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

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
    // Last: who has another AI meant that one.
    let ours = environment.program(beonux::PROGRAM).ok().map(|_| Agent {
        name: beonux::NAME.to_owned(),
        title: beonux::TITLE.to_owned(),
    });
    let config = base("XDG_CONFIG_HOME", ".config");
    // Without a theme of the person's own, a Beonux has its colours.
    let colours = if ours.is_some() { BEONUX } else { "" };
    World {
        program: dot(environment),
        itself: std::env::current_exe()
            .map(|p| p.to_string_lossy().into_owned())
            .unwrap_or_default(),
        store: Store::new(crate::state::folder(environment).join("threads")),
        agents: agents.map(agent).chain(ours).collect(),
        skills: skills(&home),
        home,
        editor: ["VISUAL", "EDITOR"]
            .into_iter()
            .filter_map(|name| environment.variable(name))
            .find(|editor| !editor.trim().is_empty())
            .unwrap_or("vi")
            .to_owned(),
        palette: std::fs::read_to_string(config.join("dotfiles/palette.env"))
            .unwrap_or_else(|_| colours.to_owned()),
        plain: environment.variable("NO_COLOR").is_some(),
        still: environment.variable("DOTFILES_NO_MOTION") == Some("1"),
        stays_in: crate::stay::stays_in(environment),
        folder,
        board: crate::watch::Board::of(environment),
        now,
    }
}

/// The `dot` of the dotfiles: the first on `PATH`, or where they put it. It is
/// empty when there is none: Graphviz has a program of that name as well.
fn dot(environment: &Environment) -> String {
    let own = environment.folder("", ".local/bin/dot");
    let mut all = environment.programs("dot").chain([own]);
    all.find(|program| is_our_dot(program, PATIENCE))
        .map(|program| program.to_string_lossy().into_owned())
        .unwrap_or_default()
}

/// How long a program may take to say its version. One that says nothing would
/// else keep the screen from opening; a version manager that is slow to start
/// ours has time enough.
const PATIENCE: Duration = Duration::from_secs(5);

/// Whether `program` is ours: its first lines say so, or its version does
/// within `patience`.
fn is_our_dot(program: &Path, patience: Duration) -> bool {
    let mut start = Vec::new();
    let read = File::open(program).and_then(|f| f.take(1024).read_to_end(&mut start));
    if read.is_ok() && String::from_utf8_lossy(&start).contains("otfiles") {
        return true;
    }
    let (tell, hears) = channel();
    let words = ["--version".to_owned()];
    let told = move |signal| {
        let _ = tell.send(signal);
    };
    let asked = Process::start(&program.to_string_lossy(), &words, "/", &[], told);
    let Ok(mut asked) = asked else { return false };
    asked.finish_input();
    let said = hears.recv_timeout(patience);
    asked.end();
    matches!(said, Ok(Signal::Line(line))
        if line.strip_prefix("dot ").is_some_and(|v| v.starts_with(|c: char| c.is_ascii_digit())))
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
    fn the_dot_of_graphviz_is_not_taken_for_ours() {
        let folder = Folder::new();
        let at = |name: &str| folder.path.join(name).to_string_lossy().into_owned();
        let path = format!("{}:{}", at("first"), at("second"));
        let environment = Environment::fixed(
            &[("HOME", &at("home")), ("PATH", &path)],
            "box",
            std::time::UNIX_EPOCH,
        );
        assert_eq!(dot(&environment), "", "there is none");
        let graphviz = "#!/bin/sh\necho 'dot - graphviz version 14.1'\n";
        folder.program("first/dot", graphviz);
        assert_eq!(dot(&environment), "", "only that of Graphviz");
        folder.program("home/.local/bin/dot", "#!/bin/sh\n# Dotfiles CLI\n");
        assert_eq!(dot(&environment), at("home/.local/bin/dot"));
        // One that hides what it is, as the shim of a version manager does.
        folder.program("second/dot", "#!/bin/sh\necho dot 0.2.584\n");
        assert_eq!(dot(&environment), at("second/dot"));
    }

    #[test]
    fn a_dot_that_says_nothing_does_not_keep_the_screen_from_opening() {
        let folder = Folder::new();
        let silent = "#!/bin/sh\ntrap '' HUP INT TERM\nsleep 60 &\nwhile :; do sleep 60; done\n";
        folder.program("dot", silent);
        let start = std::time::Instant::now();
        let patience = Duration::from_millis(200);
        assert!(!is_our_dot(&folder.path.join("dot"), patience));
        let took = start.elapsed();
        assert!(
            took >= patience && took < Duration::from_secs(20),
            "{took:?}"
        );
    }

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
        assert!(world.itself.starts_with('/'));
        assert_eq!(world.editor, "nvim -p");
        assert!(world.plain && world.still && world.palette.is_empty());
        let head = crate::threads::Head {
            id: "t".into(),
            agent: "x".into(),
            ..Default::default()
        };
        world.store.save(&head).unwrap();
        assert!(home.join(".local/state/dot/ai/threads/t.json").is_file());
        assert!((world.now)() > 1_700_000_000);
    }

    #[test]
    fn beonux_offers_its_own_ai_last() {
        let folder = Folder::new();
        fs::create_dir_all(folder.at("bin")).unwrap();
        for name in ["claude", beonux::PROGRAM] {
            let file = folder.write(&format!("bin/{name}"), "");
            fs::set_permissions(file, fs::Permissions::from_mode(0o755)).unwrap();
        }
        let path = folder.path("bin");
        let environment = Environment::fixed(&[("PATH", &path)], "box", UNIX_EPOCH);
        let world = world(&environment, folder.path.clone(), roster::TOOLS);
        let names: Vec<&str> = world.agents.iter().map(|a| &*a.name).collect();
        assert_eq!(names, ["claude", "beonux"]);
        assert_eq!(world.agents[1].title, beonux::TITLE);
    }

    #[test]
    fn a_beonux_has_its_colours_until_a_theme_is_chosen() {
        let folder = Folder::new();
        fs::create_dir_all(folder.at("bin")).unwrap();
        fs::create_dir_all(folder.at("set/dotfiles")).unwrap();
        let (path, set) = (folder.path("bin"), folder.path("set"));
        let pairs = [("PATH", &*path), ("XDG_CONFIG_HOME", &*set)];
        let environment = Environment::fixed(&pairs, "box", UNIX_EPOCH);
        let palette = || world(&environment, folder.path.clone(), roster::TOOLS).palette;
        assert_eq!(palette(), "", "another computer");
        let file = folder.write(&format!("bin/{}", beonux::PROGRAM), "");
        fs::set_permissions(file, fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(palette(), BEONUX);
        folder.write("set/dotfiles/palette.env", "MODE=dark");
        assert_eq!(palette(), "MODE=dark");
    }
}
