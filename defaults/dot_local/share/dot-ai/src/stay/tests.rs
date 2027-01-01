// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use crate::test_folder::Folder;
use std::sync::mpsc::channel;
use std::time::{Duration, UNIX_EPOCH};

/// A home whose `tmux` is the shell script `tmux`.
fn home(tmux: &str) -> (Folder, impl Fn(&[(&str, &str)]) -> Environment) {
    let folder = Folder::new();
    std::fs::create_dir(folder.path.join("bin")).unwrap();
    folder.program("bin/tmux", format!("#!/bin/sh\n{tmux}\n"));
    let home = folder.path.to_string_lossy().into_owned();
    let path = format!("{home}/bin:/usr/bin:/bin");
    let make = move |more: &[(&str, &str)]| {
        let mut all = vec![("HOME", home.as_str()), ("PATH", path.as_str())];
        all.extend(more);
        Environment::fixed(&all, "box", UNIX_EPOCH)
    };
    (folder, make)
}

fn words(command: &Command) -> Vec<String> {
    let words = command.get_args();
    words.map(|w| w.to_string_lossy().into_owned()).collect()
}

#[test]
fn a_window_starts_the_screen_or_shows_the_one_there_is() {
    let (folder, make) = home("");
    let tmux = folder.path.join("bin/tmux");
    let (program, here) = (Path::new("/p/dot-ai"), Path::new("/w/harbor"));
    let start = window(&make(&[]), program, Ask::Latest, here).unwrap();
    assert_eq!(start.get_program(), tmux.as_os_str());
    let words = words(&start);
    assert_eq!(words[..5], ["-L", "dot-ai", "-u", "start-server", ";"]);
    let stays = format!("DOT_AI_STAYS={}", tmux.display());
    let end = [
        "new-session",
        "-A",
        "-s",
        "dot-ai",
        "-n",
        "dot-ai",
        "-c",
        "/w/harbor",
    ];
    let end = end.map(str::to_owned).into_iter();
    let end = end.chain(["env".into(), stays, "/p/dot-ai".into(), "-c".into()]);
    let end = end.chain([";", "unbind", "-aq", "-T", "root"].map(str::to_owned));
    assert!(words.ends_with(&end.collect::<Vec<_>>()), "{words:?}");
    let bar = ["if", "-F", "#{@dot_bar}", "", "set -g status off", ";"];
    assert!(
        words.windows(bar.len()).any(|w| w == bar),
        "the bar of the dotfiles stays, and no other"
    );
    let gone: Vec<_> = start.get_envs().filter(|(_, v)| v.is_none()).collect();
    assert_eq!(gone.len(), 2, "one tmux in another is meant");
    let plain = window(&make(&[]), program, Ask::Here, here).unwrap();
    let words = self::words(&plain);
    assert_eq!(words[words.len() - 6], "/p/dot-ai", "with no option");
}

#[test]
fn there_is_no_window_without_tmux_or_in_the_screen_itself() {
    let (_folder, make) = home("");
    let here = Path::new("/w");
    for variable in [
        ("PATH", "/nowhere"),
        ("DOT_AI_TMUX", "0"),
        (STAYS, "/bin/tmux"),
    ] {
        let environment = make(&[variable]);
        assert!(
            window(&environment, here, Ask::Here, here).is_none(),
            "{variable:?}"
        );
    }
    assert_eq!(stays_in(&make(&[])), None);
    assert_eq!(stays_in(&make(&[(STAYS, "/t")])).as_deref(), Some("/t"));
    assert_eq!(leave("/t").get_program(), "/t");
}

#[test]
fn tmux_says_whether_the_screen_runs_on() {
    for (says, want) in [("exit 0", true), ("exit 1", false)] {
        let (_folder, make) = home(says);
        assert_eq!(is_there(&make(&[])), want);
    }
    let (_folder, make) = home("");
    assert!(!is_there(&make(&[("PATH", "/nowhere")])));
}

#[test]
fn what_is_asked_in_one_window_is_heard_by_the_screen() {
    let (folder, make) = home("");
    // A socket's path is 104 bytes at most on macOS, whose folder for
    // temporary files takes most of them.
    let environment = make(&[("XDG_STATE_HOME", folder.path.to_str().unwrap())]);
    let here = Path::new("/w/two words");
    assert!(!ask(&environment, Ask::Here, here), "nobody hears it");
    let (tell, told) = channel();
    hear(&environment, move |ask, folder| {
        let _ = tell.send((ask, folder));
    })
    .unwrap();
    for wanted in WORDS.map(|(ask, _)| ask) {
        assert!(ask(&environment, wanted, here));
        let heard = told.recv_timeout(Duration::from_secs(20)).unwrap();
        assert_eq!(heard, (wanted, here.to_owned()));
    }
    let again = hear(&environment, |_, _| {});
    assert!(
        matches!(again, Err(Refusal::Running(_))),
        "one screen hears"
    );
}

#[test]
fn what_makes_no_sense_is_not_heard() {
    for text in ["", "-c", "-x\t/w", "-c\tw", "\t"] {
        assert_eq!(read(text.as_bytes()), None, "{text:?}");
    }
    assert_eq!(read(&[0xff, 9, 0x2f]), None);
}

#[test]
fn in_tmux_every_colour_is_sent() {
    for (variables, all) in [
        (&[][..], false),
        (&[("TMUX", "")], false),
        (&[("TMUX", "/tmp/x,1,0")], true),
        (&[("TMUX", "/tmp/x,1,0"), ("NO_COLOR", "1")], false),
    ] {
        let environment = Environment::fixed(variables, "box", std::time::UNIX_EPOCH);
        assert_eq!(has_all_colours(&environment), all, "{variables:?}");
    }
}
