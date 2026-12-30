// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Every AI there is, with every access it has, in every tile of a screen:
//! the same keys do the same.
//!
//! All of it takes minutes: each combination sees a few of the tiles, others
//! than the one before it. `DOT_AI_EVERY_TILE=1` shows all of them each time.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use super::super::*;
use super::sizes::{box_is_whole, tiles};
use super::stage::{Stage, command, finish, hides, press, send, settle, shows, text, wait};
use crate::provider::{Access, Protocol, accesses, protocol};
use crate::{beonux, roster};
use petitcarnets::testing::TestProgram;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;

/// Speaks as whichever AI it is started as. It asks for `ask`, never ends for
/// `wait`, and answers all else.
const ANY: &str = r#"
number() { printf '%s' "$1" | sed 's/.*"id":\([0-9]*\).*/\1/'; }
claude() {
  say() { printf '{"type":"stream_event","event":{"delta":{"type":"text_delta","text":"%s"}}}\n' "$1"; }
  end() { printf '{"type":"result","subtype":"success"}\n'; }
  while read -r line; do case "$line" in
    *initialize*) echo '{"type":"control_response","response":{"response":{"models":[]}}}' ;;
    *interrupt*) end ;;
    *control_response*allow*) say "It ran."; end ;;
    *control_response*deny*) say "I leave it."; end ;;
    *'"user"'*ask*) echo '{"type":"control_request","request_id":"q","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"make install"}}}' ;;
    *'"user"'*wait*) say "Working on it" ;;
    *'"user"'*) echo '{"type":"system","subtype":"init","session_id":"s1","model":"m"}'; say "All is well."; end ;;
  esac; done
}
codex() {
  say() { echo '{"method":"item/agentMessage/delta","params":{"delta":"'"$1"'"}}'; }
  end() { echo '{"method":"turn/completed","params":{"turn":{"id":"u1","status":"'"$1"'"}}}'; }
  while read -r line; do case "$line" in
    *'"initialize"'*) echo '{"id":'$(number "$line")',"result":{}}' ;;
    *'"model/list"'*) echo '{"id":'$(number "$line")',"result":{"data":[]}}' ;;
    *'"thread/'*) echo '{"id":'$(number "$line")',"result":{"thread":{"id":"t1"},"model":"m"}}' ;;
    *'"turn/interrupt"'*) end interrupted ;;
    *'"turn/start"'*) echo '{"id":'$(number "$line")',"result":{}}'
      echo '{"method":"turn/started","params":{"turn":{"id":"u1"}}}'
      case "$line" in
        *'"ask'*) echo '{"id":900,"method":"item/commandExecution/requestApproval","params":{"command":"make install","cwd":"/x"}}' ;;
        *'"wait'*) say "Working on it" ;;
        *) say "All is well."; end completed ;;
      esac ;;
    *'"id":900'*accept*) say "It ran."; end completed ;;
    *'"id":900'*) say "I leave it."; end completed ;;
  esac; done
}
acp() {
  say() { echo '{"method":"session/update","params":{"sessionId":"s1","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"'"$1"'"}}}}'; }
  end() { echo '{"id":'$turn',"result":{"stopReason":"'"$1"'"}}'; }
  while read -r line; do case "$line" in
    *'"initialize"'*) echo '{"id":'$(number "$line")',"result":{"protocolVersion":1}}' ;;
    *'"session/new"'*) echo '{"id":'$(number "$line")',"result":{"sessionId":"s1"}}' ;;
    *'"session/cancel"'*) end cancelled ;;
    *'"session/prompt"'*) turn=$(number "$line")
      case "$line" in
        *'"ask'*) echo '{"id":900,"method":"session/request_permission","params":{"sessionId":"s1","toolCall":{"toolCallId":"c","title":"make install","kind":"execute"},"options":[{"optionId":"ok","name":"Allow","kind":"allow_once"},{"optionId":"no","name":"Reject","kind":"reject_once"}]}}' ;;
        *'"wait'*) say "Working on it" ;;
        *) say "All is well."; end end_turn ;;
      esac ;;
    *'"id":900'*'"ok"'*) say "It ran."; end end_turn ;;
    *'"id":900'*) say "I leave it."; end end_turn ;;
  esac; done
}
beonux() {
  while read -r line; do case "$line" in
    room) echo '{"room":4096}' ;;
    stop) echo '{"end":true}' ;;
    *'"wait'*'"}]}') echo '{"choices":[{"delta":{"content":"Working on it"}}]}' ;;
    *) echo '{"choices":[{"delta":{"content":"All is well."}}]}'; echo '{"end":true}' ;;
  esac; done
}
case "$1 $2 $3 $4" in
  "ai run "*wait*) echo "Working on it"; sleep 60 ;;
  "ai run "*) echo "All is well." ;;
  "ai start claude "*) claude ;;
  "ai start codex "*) codex ;;
  "ai start "*) acp ;;
  "beonux "*) beonux ;;
esac
"#;

/// Every AI that `dot ai` can offer.
fn all() -> Vec<Agent> {
    let agents = roster::TOOLS.iter().filter(|t| t.is_agent);
    let ours = [(beonux::NAME, beonux::TITLE)];
    let named = agents.map(|t| (t.name, t.title)).chain(ours);
    let agent = |(name, title): (&str, &str)| Agent {
        name: name.to_owned(),
        title: title.to_owned(),
    };
    named.map(agent).collect()
}

fn open(stage: &Stage, (columns, rows): (u16, u16)) -> TestProgram<Screen> {
    let mut world = stage.world();
    world.agents = all();
    world.itself.clone_from(&world.program);
    let screen = Screen::new(world, "");
    let link = screen.link();
    let test = TestProgram::new(screen, columns, rows);
    Screen::wake_with(&link, test.sender());
    test
}

/// The picture in its tiles: the box whole, no line too long.
fn fits_everywhere(test: &mut TestProgram<Screen>, what: &str) {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let (every, all) = (std::env::var_os("DOT_AI_EVERY_TILE").is_some(), tiles());
    let from = NEXT.fetch_add(1, Ordering::Relaxed);
    let some = if every { 1 } else { 9 };
    for (columns, rows) in all.into_iter().skip(from % some).step_by(some) {
        test.resize(columns, rows);
        let at = format!("{what} in {columns}x{rows}");
        box_is_whole(test, &at);
        let picture = text(test);
        let widest = picture.lines().map(petitcarnets::style::width).max();
        assert!(widest <= Some(columns.into()), "{at}:\n{picture}");
    }
}

/// Chooses the AI by its name, and then the access by the key.
fn choose(test: &mut TestProgram<Screen>, agent: &Agent, access: Option<Access>) {
    command(test, &format!("ai {}", agent.name));
    assert_eq!(
        test.model().live[test.model().at].talk.head.agent,
        agent.name
    );
    for _ in 0..Access::ALL.len() {
        let has = test.model().live[test.model().at].talk.head.access;
        if access.is_none_or(|wanted| wanted == has) {
            return;
        }
        press(test, "shift+tab");
    }
    panic!("{}: no {access:?}", agent.name);
}

/// A turn, a question answered in both ways, and a turn that is stopped.
fn works(test: &mut TestProgram<Screen>, what: &str, asks: bool) {
    send(test, "hello");
    wait(test, "All is well.");
    finish(test);
    if asks {
        for (key, then) in [("y", "It ran."), ("n", "I leave it.")] {
            send(test, "ask me");
            wait(test, "Approval needed");
            fits_everywhere(test, &format!("{what} asks"));
            test.resize(100, 30);
            settle(test);
            test.type_text(key);
            wait(test, then);
            finish(test);
        }
    }
    send(test, "wait for me");
    wait(test, "Working on it");
    fits_everywhere(test, &format!("{what} works"));
    test.resize(100, 30);
    press(test, "esc");
    wait(test, "Stopped");
    finish(test);
    // It is not lost for having been stopped.
    command(test, "clear");
    send(test, "hello");
    wait(test, "All is well.");
    finish(test);
    fits_everywhere(test, what);
}

/// `agent` with each of its accesses; how many that were.
fn with_every_access(agent: &Agent) -> usize {
    let has: Vec<Option<Access>> = match accesses(&agent.name) {
        [] => vec![None],
        some => some.iter().map(|a| Some(*a)).collect(),
    };
    for access in &has {
        let stage = Stage::new(ANY);
        let mut test = open(&stage, (100, 30));
        choose(&mut test, agent, *access);
        // A question that is asked comes to the person, but for full access:
        // there is none then.
        let asks = access.is_some_and(|a| a != Access::Full);
        works(&mut test, &format!("{} {access:?}", agent.name), asks);
    }
    has.len()
}

#[test]
fn every_ai_works_with_every_access_in_every_tile() {
    let all = all();
    let seen: usize = thread::scope(|scope| {
        let runs: Vec<_> = all
            .iter()
            .map(|agent| scope.spawn(move || with_every_access(agent)))
            .collect();
        runs.into_iter().map(|run| run.join().unwrap()).sum()
    });
    assert!(seen > 25, "only {seen}");
}

#[test]
fn an_ai_without_accesses_says_so_and_keeps_none() {
    for agent in all() {
        if !accesses(&agent.name).is_empty() {
            continue;
        }
        let stage = Stage::new(ANY);
        let mut test = open(&stage, (100, 30));
        choose(&mut test, &agent, None);
        press(&mut test, "shift+tab");
        hides(&test, "Full access");
    }
}

#[test]
fn the_talk_goes_on_from_each_kind_of_ai_to_each_other() {
    let kinds = ["claude", "codex", "agy", "ollama", beonux::NAME];
    let different: std::collections::HashSet<_> = kinds
        .iter()
        .map(|k| std::mem::discriminant(&protocol(k)))
        .collect();
    assert_eq!(different.len(), kinds.len());
    assert!(matches!(protocol("agy"), Protocol::Acp(_)));
    for from in kinds {
        for to in kinds.iter().filter(|to| **to != from) {
            let stage = Stage::new(ANY);
            let mut test = open(&stage, (100, 40));
            command(&mut test, &format!("ai {from}"));
            send(&mut test, "hello");
            wait(&mut test, "All is well.");
            finish(&mut test);
            command(&mut test, &format!("ai {to}"));
            shows(&test, &format!("Now with {to}"));
            send(&mut test, "and you?");
            finish(&mut test);
            let told = text(&test).matches("All is well.").count();
            assert_eq!(told, 2, "{from} to {to}:\n{}", text(&test));
        }
    }
}
