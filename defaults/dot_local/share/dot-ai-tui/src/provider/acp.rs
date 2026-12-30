// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Every agent that speaks the Agent Client Protocol: JSON-RPC by lines.
//!
//! The protocol has no word for "edits need no asking", so the answer to such
//! a question is given here, by what the agent says the call is.

use super::meter::Meter;
mod places;
mod unasked;

use super::{
    Access, Answer, Event, Kind, Model, Outcome, Progress, Question, Reply, Setup, Tool, Wire,
    asks, first_line, own_commands, text_of,
};
use crate::decide::{self, passes_unasked};
use crate::json::Value;
use places::is_outside;
use unasked::Unasked;

const HELLO: u64 = 1;
const SESSION: u64 = 2;
const CHOOSE: u64 = 3;

/// A session with an agent that speaks ACP.
pub struct Acp {
    agent: String,
    words: &'static [&'static str],
    setup: Setup,
    requests: u64,
    session: String,
    /// The request whose answer ends the turn.
    turn: Option<u64>,
    /// What came before the session was there.
    waiting: Option<String>,
    /// While an old session is loaded, the agent tells it all again.
    replaying: bool,
    /// The questions open: the id to answer, and the choices there are.
    open: Vec<(String, Value, Value)>,
    unasked: Unasked,
    meter: Meter,
}

impl Acp {
    /// A session with `agent`, which `words` make speak ACP.
    #[must_use]
    pub fn new(agent: &str, words: &'static [&'static str], setup: Setup) -> Self {
        Self {
            agent: agent.to_owned(),
            words,
            setup,
            requests: CHOOSE,
            session: String::new(),
            turn: None,
            waiting: None,
            replaying: false,
            open: Vec::new(),
            unasked: Unasked::default(),
            meter: Meter::default(),
        }
    }

    fn hello_answered(&mut self, result: &Value, out: &mut Reply) {
        let mut members = vec![
            ("cwd".to_owned(), self.setup.folder.as_str().into()),
            ("mcpServers".to_owned(), Value::Array(Vec::new())),
        ];
        let loads = result.at("agentCapabilities.loadSession").is_true();
        self.replaying = loads && !self.setup.session.is_empty();
        let method = if self.replaying {
            members.push(("sessionId".to_owned(), self.setup.session.as_str().into()));
            "session/load"
        } else {
            "session/new"
        };
        out.line(&call(SESSION, method, Value::Object(members)));
    }

    fn session_opened(&mut self, result: &Value, out: &mut Reply) {
        self.session = match result.get("sessionId").as_str() {
            "" => self.setup.session.clone(),
            id => id.to_owned(),
        };
        self.replaying = false;
        out.event(Event::Session(self.session.clone()));
        let (offered, current, setting) = offered_models(result);
        let wanted = self.setup.model.clone();
        if offered.iter().any(|m| m.id == wanted) && wanted != current {
            out.line(&self.choose_model(&wanted, setting));
            out.event(Event::Model(wanted));
        } else if !current.is_empty() {
            out.event(Event::Model(current));
        }
        if !offered.is_empty() {
            out.event(Event::Models(offered));
        }
        if let Some(text) = self.waiting.take() {
            self.start_turn(&text, out);
        }
    }

    fn choose_model(&self, model: &str, setting: bool) -> Value {
        let session = ("sessionId", self.session.as_str().into());
        if setting {
            let body = [
                session,
                ("configId", "model".into()),
                ("value", model.into()),
            ];
            return call(CHOOSE, "session/set_config_option", Value::object(body));
        }
        let body = [session, ("modelId", model.into())];
        call(CHOOSE, "session/set_model", Value::object(body))
    }

    fn start_turn(&mut self, text: &str, out: &mut Reply) {
        self.requests += 1;
        self.turn = Some(self.requests);
        let text = Value::object([("type", "text".into()), ("text", text.into())]);
        let body = [
            ("sessionId", self.session.as_str().into()),
            ("prompt", Value::Array(vec![text])),
        ];
        out.line(&call(self.requests, "session/prompt", Value::object(body)));
    }

    fn response(&mut self, v: &Value, out: &mut Reply) {
        let (id, result) = (v.get("id").as_u64(), v.get("result"));
        if !v.get("error").is_null() {
            // A model that cannot be chosen is no reason to end the turn.
            if id != Some(CHOOSE) {
                self.turn = None;
                out.event(Event::Done(Outcome::Failed(self.reason(v.get("error")))));
            }
            return;
        }
        match id {
            Some(HELLO) => self.hello_answered(result, out),
            Some(SESSION) => self.session_opened(result, out),
            id if id.is_some() && id == self.turn => {
                self.turn = None;
                self.open.clear();
                out.event(Event::Done(outcome(result.get("stopReason").as_str())));
            }
            _ => {}
        }
    }

    /// Why it failed and, when it is about signing in, what to do.
    fn reason(&self, error: &Value) -> String {
        let data = error.get("data").as_str();
        let message = if data.is_empty() {
            error.get("message").as_str()
        } else {
            data
        };
        if error.get("code").to_string() == "-32000" {
            let message = message.trim_end_matches('.');
            return format!("{message}. Sign in with: dot ai login {}", self.agent);
        }
        if message.contains("GOOSE_PROVIDER") {
            return "Goose has no model yet. Choose one with: goose configure".to_owned();
        }
        message.to_owned()
    }

    fn update(&mut self, update: &Value, out: &mut Reply) {
        if self.replaying {
            return;
        }
        let text = || text_of(&Value::Array(vec![update.get("content").clone()]));
        match update.get("sessionUpdate").as_str() {
            "agent_message_chunk" => out.event(Event::Text(text())),
            "agent_thought_chunk" => out.event(Event::Thought(text())),
            "tool_call" | "tool_call_update" => {
                let tool = tool(update);
                let is_news = self.unasked.saw(&tool);
                out.event(Event::Tool(tool));
                if is_news && self.setup.access == Access::Supervised {
                    out.event(Event::Note(unasked::note(&self.agent)));
                }
            }
            "available_commands_update" => {
                out.event(Event::Commands(own_commands(
                    update.get("availableCommands"),
                )));
            }
            "usage_update" => {
                let (used, size) = (update.get("used").as_u64(), update.get("size").as_u64());
                if let (Some(used), Some(size)) = (used, size) {
                    out.event(Event::Context(used, size));
                }
                let cost = update.get("cost");
                if cost.get("currency").as_str() == "USD" {
                    let is_new = self.setup.session.is_empty();
                    out.events
                        .extend(self.meter.sum(cost.get("amount"), is_new));
                }
            }
            _ => {}
        }
    }

    fn question(&mut self, v: &Value, out: &mut Reply) {
        if v.get("method").as_str() != "session/request_permission" {
            let error = Value::object([
                ("code", Value::Number("-32601".to_owned())),
                ("message", "Method not found".into()),
            ]);
            let body = [
                ("jsonrpc", "2.0".into()),
                ("id", v.get("id").clone()),
                ("error", error),
            ];
            return out.line(&Value::object(body));
        }
        let (call, options) = (v.at("params.toolCall"), v.at("params.options"));
        let asked = tool(call);
        let id = v.get("id").to_string();
        self.unasked.asked(&asked.id);
        // An id used again is a new question: the old one is not answered.
        self.open.retain(|(open, ..)| *open != id);
        self.open
            .push((id.clone(), v.get("id").clone(), options.clone()));
        let leaves = leaves(&self.setup.folder, call);
        if passes_unasked(self.setup.access as u8, asked.kind as u8, leaves) {
            out.lines.extend(self.answer(&id, Answer::Once).lines);
            return;
        }
        let given = call.get("rawInput");
        let input = if given.is_null() {
            String::new()
        } else {
            given.to_string()
        };
        let detail = [asked.output, input].into_iter().filter(|s| !s.is_empty());
        out.event(Event::Ask(Question {
            id,
            kind: asked.kind,
            title: asked.title,
            detail: detail.collect::<Vec<_>>().join("\n"),
            lasting: choice(options, "allow_always").is_some(),
        }));
    }
}

impl Wire for Acp {
    fn command(&self) -> Vec<String> {
        let words = self.words.iter().map(|w| (*w).to_owned());
        let asks = asks::words(&self.agent, self.setup.access).iter();
        let asks = asks.map(|w| (*w).to_owned());
        let agent = std::iter::once(self.agent.clone());
        agent.chain(words).chain(asks).collect()
    }

    fn greet(&mut self) -> Reply {
        let mut out = Reply::default();
        let files = [
            ("readTextFile", false.into()),
            ("writeTextFile", false.into()),
        ];
        let able = [("fs", Value::object(files)), ("terminal", false.into())];
        let client = [
            ("name", "dot".into()),
            ("version", crate::cli::version().into()),
        ];
        let body = [
            ("protocolVersion", 1_u64.into()),
            ("clientCapabilities", Value::object(able)),
            ("clientInfo", Value::object(client)),
        ];
        out.line(&call(HELLO, "initialize", Value::object(body)));
        out
    }

    fn read(&mut self, line: &str) -> Reply {
        let mut out = Reply::default();
        let Some(v) = Value::parse(line) else {
            return out;
        };
        match (v.get("method").as_str(), v.get("id").is_null()) {
            ("", _) => self.response(&v, &mut out),
            ("session/update", true) => self.update(v.at("params.update"), &mut out),
            (_, true) => {}
            (_, false) => self.question(&v, &mut out),
        }
        out
    }

    fn prompt(&mut self, text: &str) -> Reply {
        let mut out = Reply::default();
        if self.session.is_empty() {
            self.waiting = Some(text.to_owned());
        } else {
            self.start_turn(text, &mut out);
        }
        out
    }

    fn answer(&mut self, id: &str, answer: Answer) -> Reply {
        let mut out = Reply::default();
        let Some(at) = self.open.iter().position(|(open, ..)| open == id) else {
            return out;
        };
        let (_, id, options) = self.open.remove(at);
        if answer == Answer::Session {
            self.unasked.for_good();
        }
        let outcome = match chosen(&options, answer) {
            Some(option) => {
                Value::object([("outcome", "selected".into()), ("optionId", option.into())])
            }
            None => Value::object([("outcome", "cancelled".into())]),
        };
        let result = Value::object([("outcome", outcome)]);
        out.line(&Value::object([
            ("jsonrpc", "2.0".into()),
            ("id", id),
            ("result", result),
        ]));
        out
    }

    fn stop(&mut self) -> Reply {
        let mut out = Reply::default();
        if self.waiting.take().is_some() {
            out.event(Event::Done(Outcome::Stopped));
            return out;
        }
        let params = Value::object([("sessionId", self.session.as_str().into())]);
        out.line(&Value::object([
            ("jsonrpc", "2.0".into()),
            ("method", "session/cancel".into()),
            ("params", params),
        ]));
        // The protocol asks for this: every question open is cancelled.
        for (_, id, _) in std::mem::take(&mut self.open) {
            let outcome = Value::object([("outcome", "cancelled".into())]);
            let result = Value::object([("outcome", outcome)]);
            out.line(&Value::object([
                ("jsonrpc", "2.0".into()),
                ("id", id),
                ("result", result),
            ]));
        }
        out
    }
}

fn call(id: u64, method: &str, params: Value) -> Value {
    Value::object([
        ("jsonrpc", "2.0".into()),
        ("id", id.into()),
        ("method", method.into()),
        ("params", params),
    ])
}

fn choice<'a>(options: &'a Value, kind: &str) -> Option<&'a str> {
    let mut items = options.items().iter();
    let found = items.find(|o| o.get("kind").as_str() == kind)?;
    Some(found.get("optionId").as_str()).filter(|id| !id.is_empty())
}

/// The agent's choice that says what the person said, if it has one.
fn chosen(options: &Value, answer: Answer) -> Option<&str> {
    let once = match answer {
        Answer::Decline => choice(options, "reject_once"),
        Answer::Once | Answer::Session => choice(options, "allow_once"),
    };
    let always = match answer {
        Answer::Decline => choice(options, "reject_always"),
        Answer::Once | Answer::Session => choice(options, "allow_always"),
    };
    match decide::verdict(answer as u8, once.is_some(), always.is_some()) {
        decide::ALLOW_ONCE | decide::REJECT_ONCE => once,
        decide::ALLOW_ALWAYS | decide::REJECT_ALWAYS => always,
        _ => None,
    }
}

/// The files a call names, wherever the protocol has a place for one, and
/// whatever the agent calls it in its own input.
fn paths(call: &Value) -> Vec<&str> {
    let lists = [call.get("locations"), call.get("content")];
    let listed = lists.into_iter().flat_map(Value::items);
    let mut paths: Vec<&str> = listed.map(|place| place.get("path").as_str()).collect();
    add_paths(call.get("rawInput"), false, &mut paths);
    paths.retain(|path| !path.is_empty());
    paths
}

/// Adds the texts in `value` that stand under a name for a file; `is_named`,
/// when the value itself does.
fn add_paths<'a>(value: &'a Value, is_named: bool, paths: &mut Vec<&'a str>) {
    if is_named {
        paths.push(value.as_str());
    }
    for item in value.items() {
        add_paths(item, is_named, paths);
    }
    for (key, value) in value.members() {
        add_paths(value, names_a_file(key), paths);
    }
}

/// Whether a member called `key` says which file, and not what is in it.
fn names_a_file(key: &str) -> bool {
    let key = key.to_lowercase();
    let is_content = key.contains("text") || key.contains("content");
    key.contains("path") || (key.contains("file") && !is_content)
}

/// Whether a call may touch more than the project's own files. One that names
/// no file may.
fn leaves(folder: &str, call: &Value) -> bool {
    let paths = paths(call);
    paths.is_empty() || paths.iter().any(|path| is_outside(folder, path))
}

/// How a turn ended that ended for `reason`.
fn outcome(reason: &str) -> Outcome {
    match reason {
        "cancelled" => Outcome::Stopped,
        "refusal" => Outcome::Failed("The agent refused to go on.".to_owned()),
        "max_tokens" => Outcome::Failed("The answer hit its size limit.".to_owned()),
        _ => Outcome::Finished,
    }
}

/// The models a new session offers, the one in use, and whether they come as
/// a setting: the protocol has had two ways to say it.
fn offered_models(result: &Value) -> (Vec<Model>, String, bool) {
    let read = |list: &Value, id: &str| -> Vec<Model> {
        let model = |m: &Value| Model {
            id: m.get(id).as_str().to_owned(),
            name: m.get("name").as_str().to_owned(),
        };
        list.items().iter().map(model).collect()
    };
    let settings = result.get("configOptions").items();
    if let Some(s) = settings.iter().find(|s| s.get("id").as_str() == "model") {
        return (
            read(s.get("options"), "value"),
            s.get("currentValue").as_str().to_owned(),
            true,
        );
    }
    let models = result.get("models");
    let current = models.get("currentModelId").as_str().to_owned();
    (
        read(models.get("availableModels"), "modelId"),
        current,
        false,
    )
}

fn tool(update: &Value) -> Tool {
    let kind = match update.get("kind").as_str() {
        "read" | "search" => Kind::Read,
        "edit" | "delete" | "move" => Kind::Edit,
        "execute" => Kind::Run,
        "fetch" => Kind::Fetch,
        _ => Kind::Other,
    };
    let progress = match update.get("status").as_str() {
        "completed" => Progress::Done,
        "failed" => Progress::Failed,
        _ => Progress::Running,
    };
    Tool {
        id: update.get("toolCallId").as_str().to_owned(),
        kind,
        title: first_line(update.get("title").as_str(), 200),
        output: text_of(update.get("content")),
        progress,
    }
}

#[cfg(test)]
mod tests;
