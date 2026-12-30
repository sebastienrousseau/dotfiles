// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What makes an agent ask, where the protocol has no word for it.
//!
//! Some agents that speak ACP write files, or run commands, without a question
//! unless a setting of their own says otherwise. A thread that is supervised
//! gives them that setting, for its own runs only. With full access their
//! settings are left as the person has them.

use super::Access;
use crate::json::Value;
use std::fs::{self, DirBuilder, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
use std::path::Path;

/// Where Antigravity has its settings, from the home directory. The folder in
/// it is ours: its own settings stay as they are.
const ANTIGRAVITY: &str = ".gemini/antigravity-cli";
const OURS: &str = "dot-ai";

/// The words that `agent` gets after those of its protocol.
#[must_use]
pub fn words(agent: &str, access: Access) -> &'static [&'static str] {
    match agent {
        _ if access == Access::Full => &[],
        "agy" => &["--cli_dir_name", OURS],
        "qwen" => &["--approval-mode", "default"],
        _ => &[],
    }
}

/// The variables that `agent` gets. Where edits need no question, `OpenCode`
/// keeps what its own settings say about them: that may be a no.
#[must_use]
pub fn variables(agent: &str, access: Access) -> &'static [(&'static str, &'static str)] {
    match (agent, access) {
        (_, Access::Full) => &[],
        ("goose", _) => &[("GOOSE_MODE", "approve")],
        ("opencode", Access::Supervised) => &[(
            "OPENCODE_PERMISSION",
            r#"{"edit":"ask","bash":"ask","webfetch":"ask"}"#,
        )],
        ("opencode", _) => &[("OPENCODE_PERMISSION", r#"{"bash":"ask","webfetch":"ask"}"#)],
        _ => &[],
    }
}

/// Writes the settings that [`words`] name, where they are a file.
///
/// # Errors
///
/// What the system says when it cannot be written. The agent must not start
/// then: it would not ask.
pub fn prepare(agent: &str, access: Access, home: &Path) -> io::Result<()> {
    if agent != "agy" || access == Access::Full {
        return Ok(());
    }
    let place = home.join(ANTIGRAVITY);
    let own = fs::read_to_string(place.join("settings.json")).unwrap_or_default();
    let folder = place.join(OURS);
    DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(&folder)?;
    let new = folder.join(format!("settings.{}.new", std::process::id()));
    let mut options = OpenOptions::new();
    options.write(true).create(true).truncate(true).mode(0o600);
    options
        .open(&new)
        .and_then(|mut file| writeln!(file, "{}", with_a_question(&own)))
        .and_then(|()| fs::rename(&new, folder.join("settings.json")))
        .inspect_err(|_| _ = fs::remove_file(&new))
}

/// Antigravity's settings `own`, and that each file it writes is asked for.
/// Its rules that ask win over those that allow.
fn with_a_question(own: &str) -> Value {
    let mut all = Value::parse(own).unwrap_or(Value::Null);
    let asks = member(member(&mut all, "permissions"), "ask");
    let mut rules = asks.items().to_vec();
    rules.push("write_file(*)".into());
    *asks = Value::Array(rules);
    all
}

/// The member `key` of `value`, which is made an object where it is none.
fn member<'a>(value: &'a mut Value, key: &str) -> &'a mut Value {
    if !matches!(value, Value::Object(_)) {
        *value = Value::Object(Vec::new());
    }
    let Value::Object(members) = value else {
        unreachable!("it was made one above");
    };
    let at = members.iter().position(|(k, _)| k == key);
    let at = at.unwrap_or_else(|| {
        members.push((key.to_owned(), Value::Null));
        members.len() - 1
    });
    &mut members[at].1
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_folder::Folder;
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn an_agent_that_would_not_ask_is_made_to() {
        for access in [Access::Supervised, Access::Edits] {
            assert_eq!(words("agy", access), ["--cli_dir_name", "dot-ai"]);
            assert_eq!(words("qwen", access), ["--approval-mode", "default"]);
            assert_eq!(variables("goose", access), [("GOOSE_MODE", "approve")]);
            let [(name, rules)] = variables("opencode", access) else {
                panic!("one variable");
            };
            assert_eq!(*name, "OPENCODE_PERMISSION");
            let rules = Value::parse(rules).unwrap();
            assert_eq!(rules.get("bash").as_str(), "ask");
            assert_eq!(rules.get("webfetch").as_str(), "ask");
            let edits = if access == Access::Edits { "" } else { "ask" };
            assert_eq!(rules.get("edit").as_str(), edits);
        }
        for agent in ["agy", "qwen", "goose", "opencode"] {
            assert_eq!(words(agent, Access::Full), [""; 0]);
            assert_eq!(variables(agent, Access::Full), [("", ""); 0]);
        }
        assert_eq!(words("kimi", Access::Supervised), [""; 0]);
        assert_eq!(variables("kimi", Access::Supervised), [("", ""); 0]);
    }

    #[test]
    fn antigravity_keeps_its_settings_and_asks_for_each_file() {
        let home = Folder::new();
        let own = r#"{"model":"m","permissions":{"allow":["command(ls)","write_file(*)"],"ask":["mcp(*)"]}}"#;
        home.write(".gemini/antigravity-cli/settings.json", own);
        prepare("agy", Access::Supervised, &home.path).unwrap();
        let ours = home.at(".gemini/antigravity-cli/dot-ai/settings.json");
        assert_eq!(
            fs::read_to_string(&ours).unwrap(),
            own.replace(r#"["mcp(*)"]"#, r#"["mcp(*)","write_file(*)"]"#) + "\n"
        );
        assert_eq!(
            fs::metadata(&ours).unwrap().permissions().mode() & 0o777,
            0o600
        );
        // Its own file is not touched, and a second start adds nothing.
        let its = home.at(".gemini/antigravity-cli/settings.json");
        assert_eq!(fs::read_to_string(its).unwrap(), own);
        let first = fs::read_to_string(&ours).unwrap();
        prepare("agy", Access::Edits, &home.path).unwrap();
        assert_eq!(fs::read_to_string(&ours).unwrap(), first);
    }

    #[test]
    fn antigravity_asks_also_without_settings_it_can_read() {
        let asks = r#"{"permissions":{"ask":["write_file(*)"]}}"#;
        for own in ["", "// no JSON", "[1]", r#"{"permissions":[]}"#] {
            assert_eq!(with_a_question(own).to_string(), asks, "{own}");
        }
    }

    #[test]
    fn nothing_is_written_for_the_others_and_what_fails_is_said() {
        let home = Folder::new();
        prepare("goose", Access::Supervised, &home.path).unwrap();
        prepare("agy", Access::Full, &home.path).unwrap();
        assert!(!home.at(".gemini").exists());
        home.write(".gemini", "a file, no folder");
        assert!(prepare("agy", Access::Supervised, &home.path).is_err());
    }
}
