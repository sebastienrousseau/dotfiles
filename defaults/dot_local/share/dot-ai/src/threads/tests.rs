// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

use super::*;
use crate::test_folder::Folder;

fn head(id: &str, updated: u64) -> Head {
    let (id, agent, title) = (id.to_owned(), "claude".to_owned(), "a \"b\"\nc".to_owned());
    Head {
        id,
        agent,
        title,
        updated,
        access: Access::Edits,
        ..Head::default()
    }
}

fn all_kinds() -> Vec<Item> {
    let file = File {
        path: "a b".into(),
        added: 3,
        removed: 1,
    };
    let tool = |kind, progress| {
        Item::Tool(Tool {
            id: "t".into(),
            kind,
            title: "ls".into(),
            output: "x\ny".into(),
            progress,
        })
    };
    vec![
        Item::User("hi\n\u{1b}[31m".into()),
        Item::Thought("hm".into()),
        tool(Kind::Run, Progress::Done),
        tool(Kind::Edit, Progress::Failed),
        Item::Agent("**yes**".into()),
        Item::Changes("t1".into(), "t2".into(), vec![file]),
        Item::Worked(134),
        Item::Note("stopped".into()),
    ]
}

#[test]
fn a_thread_is_read_back_as_it_was_kept() {
    let folder = Folder::new();
    let store = Store::new(folder.path.join("deep/er"));
    assert_eq!(store.heads(), []);
    store.save(&head("a", 1)).unwrap();
    let (first, rest) = (&all_kinds()[..3], &all_kinds()[3..]);
    store.append("a", first).unwrap();
    store.append("a", rest).unwrap();
    store.append("a", &[]).unwrap();
    assert_eq!(store.heads(), [head("a", 1)]);
    assert_eq!(store.items("a"), all_kinds());
    assert_eq!(store.items("not-there"), []);
}

#[test]
fn a_line_cut_by_a_crash_costs_only_itself() {
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    store.append("a", &all_kinds()[..2]).unwrap();
    let path = folder.path.join("a.jsonl");
    let bytes = fs::read(&path).unwrap();
    fs::write(&path, &bytes[..bytes.len() - 5]).unwrap();
    store.append("a", &all_kinds()[6..]).unwrap();
    let kept = [
        all_kinds().remove(0),
        Item::Worked(134),
        Item::Note("stopped".into()),
    ];
    assert_eq!(store.items("a"), kept);
}

#[test]
fn pinned_threads_come_first_and_settled_ones_last() {
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    store.save(&head("old", 1)).unwrap();
    store.save(&head("new", 9)).unwrap();
    store
        .save(&Head {
            pinned: true,
            ..head("pin", 0)
        })
        .unwrap();
    store
        .save(&Head {
            settled: true,
            ..head("away", 99)
        })
        .unwrap();
    fs::write(folder.path.join("broken.json"), "{").unwrap();
    fs::write(folder.path.join("other.json"), "{}").unwrap();
    let ids: Vec<String> = store.heads().into_iter().map(|h| h.id).collect();
    assert_eq!(ids, ["pin", "new", "old", "away"]);
}

#[test]
fn only_the_person_can_read_their_threads() {
    let folder = Folder::new();
    let store = Store::new(folder.path.join("threads"));
    store.save(&head("a", 1)).unwrap();
    store.append("a", &all_kinds()).unwrap();
    let mode = |p: &str| {
        fs::metadata(folder.path.join(p))
            .unwrap()
            .permissions()
            .mode()
            & 0o777
    };
    assert_eq!(
        (
            mode("threads"),
            mode("threads/a.json"),
            mode("threads/a.jsonl")
        ),
        (0o700, 0o600, 0o600)
    );
}

#[test]
fn a_folder_others_could_read_is_closed_to_them() {
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    fs::set_permissions(&folder.path, fs::Permissions::from_mode(0o755)).unwrap();
    store.append("a", &all_kinds()).unwrap();
    let mode = fs::metadata(&folder.path).unwrap().permissions().mode();
    assert_eq!(mode & 0o777, 0o700);
}

#[test]
fn a_thread_file_cannot_give_full_access_or_name_an_option_as_agent() {
    let folder = Folder::new();
    let write = |id: &str, agent: &str| {
        let text = format!(r#"{{"agent":"{agent}","access":"full"}}"#);
        folder.write(&format!("{id}.json"), text);
    };
    for (id, agent) in [
        ("a", "claude"),
        ("b", "--help"),
        ("c", "../x"),
        ("d", "a\\u001b[2J"),
    ] {
        write(id, agent);
    }
    let heads = Store::new(folder.path.clone()).heads();
    assert_eq!((heads.len(), heads[0].id.as_str()), (1, "a"));
    assert_eq!(heads[0].access, Access::Supervised);
}

#[test]
fn a_removed_thread_is_gone_with_all_it_said() {
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    store.save(&head("a", 1)).unwrap();
    store.append("a", &all_kinds()).unwrap();
    store.remove("a").unwrap();
    assert_eq!(fs::read_dir(&folder.path).unwrap().count(), 0);
    assert!(store.remove("a").is_err());
    store.save(&head("empty", 1)).unwrap();
    store.remove("empty").unwrap();
    // What was said is still there: that must be told.
    store.save(&head("b", 1)).unwrap();
    fs::create_dir(folder.path.join("b.jsonl")).unwrap();
    assert!(store.remove("b").is_err());
}

#[test]
fn a_thread_has_a_line_for_each_item_and_no_other() {
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    store.append("a", &all_kinds()[..2]).unwrap();
    store.append("a", &all_kinds()[2..]).unwrap();
    let kept = fs::read_to_string(folder.path.join("a.jsonl")).unwrap();
    assert_eq!(kept.lines().count(), all_kinds().len());
    assert!(kept.lines().all(|line| Value::parse(line).is_some()));
    // One of a later release is left out.
    folder.write("a.jsonl", format!("{{\"type\":\"new\"}}\n{kept}"));
    assert_eq!(store.items("a"), all_kinds());
}

#[test]
fn a_file_that_is_no_thread_is_not_listed() {
    use std::os::unix::ffi::OsStringExt;
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    let name = std::ffi::OsString::from_vec(b"\xff.json".to_vec());
    // Some systems allow no such name.
    let _ = fs::write(folder.path.join(name), "{}");
    folder.write("a.json", "no JSON");
    folder.write("b.txt", "{}");
    assert_eq!(store.heads(), []);
}

#[test]
fn a_file_that_cannot_be_written_is_an_error() {
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    let draft = format!("a.{}.new", std::process::id());
    for name in [draft.as_str(), "a.jsonl"] {
        fs::create_dir(folder.path.join(name)).unwrap();
    }
    assert!(store.save(&head("a", 1)).is_err());
    let items = [Item::User("x".into())];
    assert!(store.append("a", &items).is_err());
    // An empty one is as good as none.
    folder.write("b.jsonl", "");
    store.append("b", &items).unwrap();
    assert_eq!(store.items("b"), items);
}

/// Where the test below finds its folder when it runs itself.
const NO_ROOM: &str = "DOT_AI_TEST_NO_ROOM";

#[test]
fn a_write_that_stops_halfway_leaves_nothing_behind() {
    let first = [Item::User("first".into()), Item::Agent("yes".into())];
    let long = [
        Item::User("second".into()),
        Item::Agent("a".repeat(5_000_000)),
    ];
    if let Ok(folder) = std::env::var(NO_ROOM) {
        // Here no file can grow beyond the limit: the first line fits.
        let store = Store::new(folder.into());
        assert!(store.append("a", &long).is_err());
        return;
    }
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    store.append("a", &first).unwrap();
    let limited = r#"trap '' XFSZ; ulimit -f 2048; exec "$0" --exact "$1""#;
    let name = "threads::tests::a_write_that_stops_halfway_leaves_nothing_behind";
    let ran = std::process::Command::new("sh")
        .args(["-c", limited])
        .arg(std::env::current_exe().unwrap())
        .arg(name)
        .env(NO_ROOM, &folder.path)
        .env("LLVM_PROFILE_FILE", "/dev/null")
        .output()
        .unwrap();
    let said = String::from_utf8_lossy(&ran.stdout);
    assert!(ran.status.success() && said.contains("1 passed"), "{said}");
    assert_eq!(store.items("a"), first);
    store.append("a", &long).unwrap();
    assert_eq!(store.items("a"), [first, long].concat());
}

#[test]
fn a_line_is_joined_with_what_another_screen_wrote() {
    let folder = Folder::new();
    let store = Store::new(folder.path.clone());
    let was = Head {
        model: "big".into(),
        session: "s1".into(),
        ..head("a", 5)
    };
    // Nothing is there: ours is kept as it is.
    assert_eq!(store.update(&was, &was).unwrap(), was);
    let theirs = Head {
        agent: "codex".into(),
        model: String::new(),
        session: "s2".into(),
        folder: "/w".into(),
        access: Access::Auto,
        pinned: true,
        updated: 9,
        ..was.clone()
    };
    store.save(&theirs).unwrap();
    let ours = Head {
        title: "ours".into(),
        branch: "main".into(),
        updated: 7,
        ..was.clone()
    };
    let both = Head {
        title: "ours".into(),
        branch: "main".into(),
        ..theirs.clone()
    };
    assert_eq!(store.update(&was, &ours).unwrap(), both);
    assert_eq!(store.heads(), [both]);
    // An agent, its model and its session are never mixed.
    let ours = Head {
        session: "s3".into(),
        access: Access::Supervised,
        ..was.clone()
    };
    let joined = store.update(&was, &ours).unwrap();
    assert_eq!(
        (&*joined.agent, &*joined.model, &*joined.session),
        ("claude", "big", "s3")
    );
    assert_eq!(joined.access, Access::Supervised);
}

#[test]
fn a_write_is_taken_back_unless_somebody_wrote_after_it() {
    let folder = Folder::new();
    let path = folder.write("a.jsonl", "first\n");
    let open = || private().append(true).open(&path).unwrap();
    let mut counted = Counted {
        file: open(),
        written: 0,
    };
    counted.write_all(b"half").unwrap();
    counted.take_back().unwrap();
    assert_eq!(fs::read_to_string(&path).unwrap(), "first\n");
    counted.written = 0;
    counted.write_all(b"half").unwrap();
    open().write_all(b"theirs").unwrap();
    counted.take_back().unwrap();
    assert_eq!(fs::read_to_string(&path).unwrap(), "first\nhalftheirs");
}

#[test]
fn a_thread_on_a_full_disk_is_an_error() {
    // Linux has a file that is always full; elsewhere it cannot be made.
    let folder = Folder::new();
    std::os::unix::fs::symlink("/dev/full", folder.path.join("a.jsonl")).unwrap();
    let store = Store::new(folder.path.clone());
    assert!(store.append("a", &[Item::Worked(1)]).is_err());
}
