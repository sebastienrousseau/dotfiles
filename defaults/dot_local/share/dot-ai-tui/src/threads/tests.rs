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
    for name in ["a.new", "a.jsonl"] {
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
