// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The list of sessions, and what each was about.

use super::*;
use crate::test_folder::{Folder, set_written};

fn roots(folder: &Folder) -> Roots {
    Roots {
        claude: folder.at("claude"),
        codex: folder.at("codex"),
    }
}

/// The summary of the only session, whose lines these are.
fn summary(agent: Agent, lines: &[&str]) -> Option<Summary> {
    let folder = Folder::new();
    let name = match agent {
        Agent::Claude => "claude/-work-shop/s-1.jsonl",
        Agent::Codex => "codex/2026/11/09/rollout-1.jsonl",
    };
    folder.write(name, lines.join("\n") + "\n");
    let found = list(&roots(&folder));
    assert_eq!(found.iter().map(|t| t.agent).collect::<Vec<_>>(), [agent]);
    found[0].summary()
}

#[test]
fn the_roots_are_where_the_agents_are_told_to_write() {
    let of = |variables: &[(&str, &str)]| {
        let roots = Roots::of(&Environment::fixed(
            variables,
            "box",
            SystemTime::UNIX_EPOCH,
        ));
        [roots.claude, roots.codex].map(|path| path.display().to_string())
    };
    assert_eq!(
        of(&[("HOME", "/h")]),
        ["/h/.claude/projects", "/h/.codex/sessions"]
    );
    let told = [
        ("CLAUDE_CONFIG_DIR", "/x/claude"),
        ("CODEX_HOME", "/x/codex"),
    ];
    assert_eq!(of(&told), ["/x/claude/projects", "/x/codex/sessions"]);
}

#[test]
fn the_list_has_every_session_with_the_last_one_first() {
    let folder = Folder::new();
    let files = [
        ("claude/-work-a/old.jsonl", 100),
        ("codex/2024/02/29/rollout-b.jsonl", 300),
        ("claude/-work-b/new.jsonl", 500),
        ("codex/2026/11/09/rollout-a.jsonl", 400),
        // None of these is a session.
        ("claude/-work-a/old/subagents/agent-1.jsonl", 900),
        ("claude/stray.jsonl", 900),
        ("claude/-work-a/notes.txt", 900),
        ("codex/stray.jsonl", 900),
    ];
    for (name, seconds) in files {
        set_written(&folder.write(name, "x"), seconds);
    }
    let found = list(&roots(&folder));
    let names: Vec<String> = found.iter().map(Transcript::stem).collect();
    assert_eq!(names, ["new", "rollout-a", "rollout-b", "old"]);
    assert_eq!(found[0].size, 1);
    assert_eq!(list(&roots(&Folder::new())), []);
}

#[test]
fn a_claude_session_is_told_by_its_title_or_its_first_prompt() {
    let start = [
        r#"{"type":"summary","summary":"x"}"#,
        r#"{"type":"user","isMeta":true,"cwd":"/work/shop","gitBranch":"main","message":{"content":"Caveat"}}"#,
        r#"{"type":"user","cwd":"/work/shop","message":{"content":"<command-name>/clear</command-name>"}}"#,
        r#"{"type":"user","isSidechain":true,"message":{"content":"a subagent's"}}"#,
        r#"{"type":"assistant","message":{"content":[{"type":"text","text":"not a prompt"}]}}"#,
        r#"{"type":"user","message":{"content":[{"type":"image"},{"type":"text","text":"Mend the\nshop\u001b[2J"}]}}"#,
        r#"{"type":"user","message":{"content":"and then the till"}}"#,
    ];
    let session = summary(Agent::Claude, &start).unwrap();
    assert_eq!(
        (session.id.as_str(), session.folder.as_str()),
        ("s-1", "/work/shop")
    );
    assert_eq!(session.branch, "main");
    assert_eq!(session.title, "Mend the shop\u{FFFD}[2J");
    let titled = [
        &start[..],
        &[
            r#"{"type":"ai-title","aiTitle":"First title"}"#,
            r#"{"type":"ai-title","aiTitle":"Mend the shop"}"#,
            r#"{"type":"ai-title","aiTitle":""}"#,
            r#"{"aiTitle":"#,
        ],
    ]
    .concat();
    assert_eq!(
        summary(Agent::Claude, &titled).unwrap().title,
        "Mend the shop"
    );
}

#[test]
fn a_codex_session_is_told_by_its_first_prompt() {
    let instructions = format!(
        r#"{{"type":"session_meta","payload":{{"id":"th-1","cwd":"/work/till","git":{{"commit":"c","branch":"feat/x"}},"base_instructions":"{}"}}}}"#,
        "i".repeat(300_000)
    );
    let lines = [
        instructions.as_str(),
        r#"{"type":"response_item","payload":{"type":"message","message":{"not":"text"}}}"#,
        r#"{"type":"event_msg","payload":{"type":"user_message","message":" "}}"#,
        r#"{"type":"event_msg","payload":{"type":"user_message","message":"Count the coins"}}"#,
        r#"{"type":"event_msg","payload":{"type":"user_message","message":"again"}}"#,
    ];
    let session = summary(Agent::Codex, &lines).unwrap();
    assert_eq!(
        (session.id.as_str(), session.folder.as_str()),
        ("th-1", "/work/till")
    );
    assert_eq!(
        (session.branch.as_str(), session.title.as_str()),
        ("feat/x", "Count the coins")
    );
}

#[test]
fn a_session_in_which_nothing_was_said_has_no_summary() {
    assert_eq!(summary(Agent::Claude, &["{}", "not json"]), None);
    assert_eq!(summary(Agent::Codex, &[""]), None);
    let folder = Folder::new();
    folder.write("claude/p/s.jsonl", "{}\n");
    let found = list(&roots(&folder));
    std::fs::remove_file(&found[0].path).unwrap();
    assert_eq!(found[0].summary(), None, "it went meanwhile");
}

#[test]
fn a_long_title_is_cut() {
    let line = format!(
        r#"{{"type":"user","cwd":"/w","message":{{"content":"{}"}}}}"#,
        "é".repeat(900)
    );
    assert_eq!(
        summary(Agent::Claude, &[&line]).unwrap().title,
        "é".repeat(200)
    );
}

#[test]
fn an_agent_has_the_name_the_roster_gives_it() {
    let names: Vec<&str> = crate::roster::TOOLS.iter().map(|tool| tool.name).collect();
    assert!(
        [Agent::Claude, Agent::Codex]
            .iter()
            .all(|agent| names.contains(&agent.name()))
    );
}
