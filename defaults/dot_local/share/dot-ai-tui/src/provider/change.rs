// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What an agent asks for, in words a person can read, the same for each
//! agent: the file, and the change as lines that begin with `-` and `+`. All
//! that the agent gave is there, so that nobody allows what they could not
//! read.

use crate::json::Value;
use crate::provider::Kind;

/// How many lines that stay are shown on each side of a change.
const BESIDE: usize = 2;

/// What some text is of a change.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Part {
    Path,
    Old,
    New,
    Patch,
    Other,
}

/// Whether a member called `key` says which file, and not what is in it.
pub(super) fn names_a_file(key: &str) -> bool {
    let key = key.to_lowercase();
    let is_content = key.contains("text") || key.contains("content");
    key.contains("path") || (key.contains("file") && !is_content)
}

/// What the member called `key` is, in the words the agents have for it.
fn part(key: &str) -> Part {
    let key = key.to_lowercase().replace(['_', '-'], "");
    match key.as_str() {
        "oldstring" | "oldstr" | "oldtext" | "old" | "search" => Part::Old,
        "newstring" | "newstr" | "newtext" | "newsource" | "new" | "replace" | "content"
        | "contents" | "filetext" => Part::New,
        "diff" | "patch" | "unifieddiff" => Part::Patch,
        _ if names_a_file(&key) => Part::Path,
        _ => Part::Other,
    }
}

/// `path` from the project in `folder` on; in full when it is outside, or may
/// lead there.
pub(super) fn short<'a>(folder: &str, path: &'a str) -> &'a str {
    let inside = path.strip_prefix(folder).and_then(|p| p.strip_prefix('/'));
    let leads_out = path.split('/').any(|step| step == "..");
    inside
        .filter(|rest| !leads_out && !folder.is_empty() && !rest.is_empty())
        .unwrap_or(path)
}

/// `lines`, each with `sign` before it.
fn signed<'a>(sign: char, lines: impl IntoIterator<Item = &'a str>) -> String {
    let lines = lines.into_iter().map(|line| format!("{sign}{line}"));
    lines.collect::<Vec<_>>().join("\n")
}

/// What of `old` is `new`: the lines that differ, and two on each side.
fn replaced(old: &str, new: &str) -> String {
    let (was, is): (Vec<&str>, Vec<&str>) = (old.lines().collect(), new.lines().collect());
    let same =
        |pairs: &mut dyn Iterator<Item = (&&str, &&str)>| pairs.take_while(|(a, b)| a == b).count();
    let first = same(&mut was.iter().zip(&is));
    let last = same(&mut was[first..].iter().rev().zip(is[first..].iter().rev()));
    let (gone, made) = (&was[first..was.len() - last], &is[first..is.len() - last]);
    let before = &was[first.saturating_sub(BESIDE)..first];
    let after = &was[was.len() - last..][..last.min(BESIDE)];
    let mut parts = [(' ', before), ('-', gone), ('+', made), (' ', after)];
    if gone.is_empty() && made.is_empty() {
        // Not a line differs, but the end of one, or nothing at all.
        parts = [('-', &was), ('+', &is), (' ', &[]), (' ', &[])];
    }
    let parts = parts.map(|(sign, lines)| signed(sign, lines.iter().copied()));
    let parts: Vec<String> = parts.into_iter().filter(|part| !part.is_empty()).collect();
    parts.join("\n")
}

/// A patch, with the paths of its head short. After its head nothing is
/// touched: that is what the file will hold.
fn patch(folder: &str, text: &str) -> String {
    let mut is_head = true;
    let long = [format!("a{folder}/"), format!("b{folder}/")];
    let line = |line: &str| {
        is_head &= !line.starts_with("@@");
        if !is_head || folder.is_empty() {
            return line.to_owned();
        }
        let word = |word: &str| {
            let of = long.iter().find(|long| word.starts_with(long.as_str()));
            of.map_or(word.to_owned(), |long| {
                format!("{}/{}", &long[..1], &word[long.len()..])
            })
        };
        line.split(' ').map(word).collect::<Vec<_>>().join(" ")
    };
    text.trim_matches('\n')
        .lines()
        .map(line)
        .collect::<Vec<_>>()
        .join("\n")
}

/// What the agent gave with a call of `kind`, a line or more for each member.
pub(super) fn input(folder: &str, kind: Kind, given: &Value) -> String {
    if given.members().is_empty() {
        return match given {
            Value::Null | Value::Object(_) => String::new(),
            Value::String(text) => text.clone(),
            other => other.to_string(),
        };
    }
    let part_of = |key: &str| {
        if kind == Kind::Edit {
            part(key)
        } else {
            Part::Other
        }
    };
    let mut members: Vec<_> = given
        .members()
        .iter()
        .map(|(k, v)| (part_of(k), k, v))
        .collect();
    // The file first, and what goes before what comes; the rest as it stands.
    members.sort_by_key(|(part, ..)| *part);
    let files = members
        .iter()
        .filter(|(part, ..)| *part == Part::Path)
        .count();
    let pair = pair(&members);
    let lines = members
        .into_iter()
        .map(|(part, key, value)| match (part, value) {
            (Part::Path, Value::String(s)) if files == 1 => short(folder, s).to_owned(),
            (Part::Path, Value::String(s)) => format!("{key}: {}", short(folder, s)),
            (Part::Old, _) if pair.is_some() => pair.clone().unwrap_or_default(),
            (Part::New, _) if pair.is_some() => String::new(),
            (Part::Old, Value::String(s)) => signed('-', s.lines()),
            (Part::New, Value::String(s)) => signed('+', s.lines()),
            (Part::Patch, Value::String(s)) => patch(folder, s),
            (_, Value::String(s)) if s.contains('\n') => format!("{key}:\n{s}"),
            (_, Value::String(s)) => format!("{key}: {s}"),
            (_, list) if is_a_list_of_changes(kind, list) => {
                let each = list.items().iter().map(|one| input(folder, kind, one));
                each.collect::<Vec<_>>().join("\n")
            }
            (_, other) => format!("{key}: {other}"),
        });
    let mut lines: Vec<String> = lines.collect();
    lines.retain(|line| !line.is_empty());
    lines.join("\n")
}

/// What a call replaces, when it gives one text for one other.
fn pair(members: &[(Part, &String, &Value)]) -> Option<String> {
    let only = |wanted: Part| {
        let mut texts = members.iter().filter(|(part, ..)| *part == wanted);
        match (texts.next()?.2, texts.next()) {
            (Value::String(text), None) => Some(text.as_str()),
            _ => None,
        }
    };
    let (old, new) = (only(Part::Old)?, only(Part::New)?);
    Some(replaced(old, new))
}

/// What a call of the agent client protocol asks for: the changes it says it
/// will make, and what else it was given.
pub(super) fn of_call(folder: &str, kind: Kind, call: &Value) -> String {
    let places = call.get("content").items().iter();
    let changes: Vec<String> = places
        .filter(|place| place.get("type").as_str() == "diff")
        .map(|place| {
            let members = ["path", "oldText", "newText"];
            let given = members.map(|name| (name.to_owned(), place.get(name).clone()));
            let given = given.into_iter().filter(|(_, value)| !value.is_null());
            input(folder, Kind::Edit, &Value::Object(given.collect()))
        })
        .collect();
    let shown = changes.join("\n");
    if shown.is_empty() {
        return input(folder, kind, call.get("rawInput"));
    }
    // The change itself is there already, whatever the agent calls its parts.
    let lines: Vec<&str> = shown.lines().collect();
    let is_there = |line: &str| lines.iter().any(|l| l.get(1..) == Some(line));
    let is_new = |(key, value): &&(String, Value)| match (part(key), value) {
        (Part::Path, value) => !lines.contains(&short(folder, value.as_str())),
        (Part::Other, Value::String(s)) => s.is_empty() || !s.lines().all(is_there),
        (Part::Other, value) => !is_a_list_of_changes(Kind::Edit, value),
        _ => false,
    };
    let rest = call.get("rawInput").members().iter().filter(is_new);
    let rest = Value::Object(rest.cloned().collect());
    let rest = input(folder, Kind::Other, &rest);
    format!("{shown}\n{rest}").trim_end_matches('\n').to_owned()
}

fn is_a_list_of_changes(kind: Kind, list: &Value) -> bool {
    let all = list.items();
    let is_change = |one: &Value| !one.members().is_empty();
    kind == Kind::Edit && !all.is_empty() && all.iter().all(is_change)
}

/// A change as Codex tells it: a whole file where one is made or deleted, else
/// a patch.
pub(super) fn of_codex(folder: &str, change: &Value) -> String {
    let (path, text) = (change.get("path").as_str(), change.get("diff").as_str());
    let kind = change.at("kind.type").as_str();
    let to = change.at("kind.move_path").as_str();
    let change = match kind {
        "add" if !text.starts_with("@@") => signed('+', text.lines()),
        "delete" if !text.starts_with("@@") => signed('-', text.lines()),
        _ => patch(folder, text),
    };
    let what = match (kind, to) {
        ("delete", _) => format!("{} (deleted)", short(folder, path)),
        (_, "") => short(folder, path).to_owned(),
        (_, to) => format!("{} -> {}", short(folder, path), short(folder, to)),
    };
    format!("{what}\n{change}")
        .trim_end_matches('\n')
        .to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn asked(kind: Kind, given: &str) -> String {
        input("/w/app", kind, &Value::parse(given).unwrap())
    }

    #[test]
    fn a_change_reads_the_same_whichever_agent_asks() {
        for given in [
            r#"{"file_path":"/w/app/a.txt","old_string":"one\ntwo","new_string":"2"}"#,
            r#"{"newText":"2","oldText":"one\ntwo","path":"/w/app/a.txt"}"#,
            r#"{"path":"a.txt","edits":[{"old":"one\ntwo","new":"2"}]}"#,
        ] {
            assert_eq!(asked(Kind::Edit, given), "a.txt\n-one\n-two\n+2", "{given}");
        }
        let new = r#"{"Content":"hello\n\nyou\n","Overwrite":true,"Path":"/w/app/b/new.txt"}"#;
        assert_eq!(
            asked(Kind::Edit, new),
            "b/new.txt\n+hello\n+\n+you\nOverwrite: true"
        );
    }

    #[test]
    fn only_what_changes_is_shown_with_the_lines_beside_it() {
        let old = "1\n2\n3\n4\n5\n6\n7\n8\n";
        assert_eq!(
            replaced(old, "1\n2\n3\nfour\n5\n6\n7\n8\n"),
            " 2\n 3\n-4\n+four\n 5\n 6"
        );
        assert_eq!(replaced(old, "1\n2\n3\n4\n5\n6\n7\n8\n9\n"), " 7\n 8\n+9");
        assert_eq!(replaced("a\na\na", "a\na"), " a\n a\n-a");
        assert_eq!(replaced("a\n\nb", "a\nb"), " a\n-\n b");
        assert_eq!(replaced("a\n", "a"), "-a\n+a", "the end of a line");
        let one = r#"{"path":"a","oldText":"x","newText":"","new":"z"}"#;
        assert_eq!(asked(Kind::Edit, one), "a\n-x\n+z", "two texts are no pair");
    }

    #[test]
    fn a_change_that_the_protocol_tells_is_shown_once() {
        let shown = |call: &str| of_call("/w/app", Kind::Edit, &Value::parse(call).unwrap());
        let diff = r#"{"type":"diff","path":"/w/app/a","oldText":"x","newText":"y"}"#;
        let raw = r#"{"file_path":"/w/app/a","old_string":"x","edits":[{"old":"x"}],"to_path":"/etc/a","all":true,"Target":"x","why":"xy"}"#;
        let call = format!(r#"{{"content":[{{"type":"content"}},{diff}],"rawInput":{raw}}}"#);
        assert_eq!(
            shown(&call),
            "a\n-x\n+y\nto_path: /etc/a\nall: true\nwhy: xy"
        );
        let new = r#"{"content":[{"type":"diff","path":"/w/app/a","oldText":null,"newText":"y"}]}"#;
        assert_eq!(shown(new), "a\n+y");
        assert_eq!(shown(r#"{"rawInput":{"path":"/w/app/a"}}"#), "a");
        assert_eq!(shown(r#"{"rawInput":{}}"#), "");
    }

    #[test]
    fn a_patch_has_short_names_and_the_lines_of_the_file_as_they_are() {
        let given = r#"{"fileName":"/w/app/a.txt","diff":"\ndiff --git a/w/app/a.txt b/w/app/a.txt\nnew file mode 100755\n--- a/dev/null\n+++ b/w/app/a.txt\n@@ -1,0 +1,1 @@\n+see b/w/app/a.txt\n"}"#;
        let shown = "a.txt\ndiff --git a/a.txt b/a.txt\nnew file mode 100755\n--- a/dev/null\n+++ b/a.txt\n@@ -1,0 +1,1 @@\n+see b/w/app/a.txt";
        assert_eq!(asked(Kind::Edit, given), shown);
        assert_eq!(patch("", "--- a/x"), "--- a/x");
    }

    #[test]
    fn a_file_outside_the_project_is_named_in_full() {
        for path in [
            "/etc/a",
            "/w/app2/a",
            "/w/app/../a",
            "/w/app",
            "/w/app/",
            "../a",
        ] {
            assert_eq!(short("/w/app", path), path);
        }
        assert_eq!(short("", "/a"), "/a");
        let given = r#"{"source_path":"/w/app/a","target_path":"/etc/b"}"#;
        let shown = "source_path: a\ntarget_path: /etc/b";
        assert_eq!(asked(Kind::Edit, given), shown);
    }

    #[test]
    fn nothing_an_agent_gives_is_left_out() {
        let given = r#"{"command":"ls\nrm x","cwd":"/w/app","new":"n","n":[1],"o":{"p":null},"file_path":"/w/app/a"}"#;
        let shown =
            "command:\nls\nrm x\ncwd: /w/app\nnew: n\nn: [1]\no: {\"p\":null}\nfile_path: /w/app/a";
        assert_eq!(asked(Kind::Run, given), shown);
        let odd = r#"{"path":["a"],"content":5,"edits":[],"list":[{"a":1},2]}"#;
        let shown = "path: [\"a\"]\ncontent: 5\nedits: []\nlist: [{\"a\":1},2]";
        assert_eq!(asked(Kind::Edit, odd), shown);
        for (given, shown) in [("null", ""), (r#""rm x""#, "rm x"), ("[1]", "[1]")] {
            assert_eq!(asked(Kind::Run, given), shown);
        }
    }

    #[test]
    fn a_change_of_codex_is_shown_with_its_file() {
        let shown = |change: &str| of_codex("/w/app", &Value::parse(change).unwrap());
        let add = r#"{"path":"/w/app/a","kind":{"type":"add"},"diff":"one\ntwo\n"}"#;
        assert_eq!(shown(add), "a\n+one\n+two");
        let delete = r#"{"path":"/w/app/a","kind":{"type":"delete"},"diff":"one\n"}"#;
        assert_eq!(shown(delete), "a (deleted)\n-one");
        let to = r#"{"path":"/w/app/a","kind":{"type":"update","move_path":"/etc/b"},"diff":"@@ -1 +1 @@\n-1\n+2\n"}"#;
        assert_eq!(shown(to), "a -> /etc/b\n@@ -1 +1 @@\n-1\n+2");
        for kind in ["add", "delete"] {
            let given =
                format!(r#"{{"path":"b","kind":{{"type":"{kind}"}},"diff":"@@ -0 +1 @@\n+1"}}"#);
            assert!(shown(&given).ends_with("\n@@ -0 +1 @@\n+1"), "{kind}");
        }
        assert_eq!(shown(r#"{"path":"b"}"#), "b");
    }

    #[test]
    fn a_text_for_another_shows_only_what_differs() {
        let show = |old: &str, new: &str| {
            let given = [("old_string", old.into()), ("new_string", new.into())];
            input("/w", Kind::Edit, &Value::object(given))
        };
        assert_eq!(show("a\nb\nc", "a\nX\nc"), " a\n-b\n+X\n c");
        assert_eq!(show("", "a\nb"), "+a\n+b");
        assert_eq!(show("a\nb", ""), "-a\n-b");
        assert_eq!(show("", ""), "");
    }
}
