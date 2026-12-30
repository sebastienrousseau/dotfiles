// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Codex: its app server, JSON-RPC by lines.

use super::meter::Meter;
use super::{
    Access, Answer, Event, Kind, Model, Outcome, Progress, Question, Reply, Setup, Tool, Wire,
    change, first_line, places,
};
use crate::decide::passes_unasked;
use crate::json::Value;
use reads::only_reads;

const HELLO: u64 = 1;
const MODELS: u64 = 2;
const THREAD: u64 = 3;

/// A session with Codex.
pub struct Codex {
    setup: Setup,
    requests: u64,
    thread: String,
    turn: String,
    /// A message that came before the thread was there.
    waiting: Vec<String>,
    /// Stop was asked before the turn had a name.
    stop_asked: bool,
    /// The questions open: the id to answer, as it came.
    open: Vec<(String, Value)>,
    /// The files of each change of this turn, by the change's id: a question
    /// about one names the id alone.
    /// Whether each stays in the project comes last.
    changes: Vec<(String, String, bool)>,
    meter: Meter,
}

impl Codex {
    /// A session, not yet begun.
    #[must_use]
    pub fn new(setup: Setup) -> Self {
        Self {
            setup,
            requests: THREAD,
            thread: String::new(),
            turn: String::new(),
            waiting: Vec::new(),
            stop_asked: false,
            open: Vec::new(),
            changes: Vec::new(),
            meter: Meter::default(),
        }
    }

    fn next(&mut self) -> u64 {
        self.requests += 1;
        self.requests
    }

    /// When it asks, and what its own sandbox lets it write.
    fn limits(&self) -> (&'static str, &'static str) {
        match self.setup.access {
            // It asks before every edit, and every command that does more than
            // read. Told that all is read-only, it gave up instead.
            Access::Supervised | Access::Edits => ("untrusted", "workspace-write"),
            Access::Auto => ("on-request", "workspace-write"),
            Access::Full => ("never", "danger-full-access"),
        }
    }

    fn open_thread(&self, out: &mut Reply) {
        let (approval, sandbox) = self.limits();
        let mut members = vec![
            ("cwd".to_owned(), self.setup.folder.as_str().into()),
            ("approvalPolicy".to_owned(), approval.into()),
            ("sandbox".to_owned(), sandbox.into()),
        ];
        // Always said: with some accounts it would ask a model otherwise.
        let who = if self.setup.access == Access::Auto {
            "auto_review"
        } else {
            "user"
        };
        members.push(("approvalsReviewer".to_owned(), who.into()));
        if !self.setup.model.is_empty() {
            members.push(("model".to_owned(), self.setup.model.as_str().into()));
        }
        let method = if self.setup.session.is_empty() {
            "thread/start"
        } else {
            members.push(("threadId".to_owned(), self.setup.session.as_str().into()));
            members.push(("excludeTurns".to_owned(), true.into()));
            "thread/resume"
        };
        out.line(&call(THREAD, method, Value::Object(members)));
    }

    fn turn_line(&mut self, text: &str) -> Value {
        let input = Value::object([("type", "text".into()), ("text", text.into())]);
        let input = Value::Array(vec![input]);
        let thread = self.thread.as_str().into();
        let id = self.next();
        if self.turn.is_empty() {
            return call(
                id,
                "turn/start",
                Value::object([("threadId", thread), ("input", input)]),
            );
        }
        let turn = self.turn.as_str().into();
        let body = [
            ("threadId", thread),
            ("expectedTurnId", turn),
            ("input", input),
        ];
        call(id, "turn/steer", Value::object(body))
    }

    fn response(&mut self, v: &Value, out: &mut Reply) {
        let failed = v.at("error.message").as_str();
        let result = v.get("result");
        match v.get("id").as_u64() {
            Some(HELLO) if failed.is_empty() => {
                out.line(&Value::object([("method", "initialized".into())]));
                out.line(&call(MODELS, "model/list", Value::object([])));
                self.open_thread(out);
            }
            Some(MODELS) => models(result.get("data"), out),
            Some(THREAD) if failed.is_empty() => {
                result.at("thread.id").as_str().clone_into(&mut self.thread);
                out.event(Event::Session(self.thread.clone()));
                self.meter.serve(result.get("serviceTier"));
                result
                    .get("model")
                    .as_str()
                    .clone_into(&mut self.setup.model);
                out.event(Event::Model(self.setup.model.clone()));
                for text in std::mem::take(&mut self.waiting) {
                    let line = self.turn_line(&text);
                    out.line(&line);
                }
            }
            _ if !failed.is_empty() => {
                out.event(Event::Done(Outcome::Failed(failed.to_owned())));
            }
            _ => {}
        }
    }

    fn turn_ended(&mut self, turn: &Value, out: &mut Reply) {
        self.turn.clear();
        self.open.clear();
        self.changes.clear();
        self.stop_asked = false;
        out.event(Event::Done(match turn.get("status").as_str() {
            "failed" => Outcome::Failed(turn.at("error.message").as_str().to_owned()),
            "interrupted" => Outcome::Stopped,
            _ => Outcome::Finished,
        }));
    }

    /// The tokens of the thread, or of one of its helpers.
    fn usage(&mut self, params: &Value, out: &mut Reply) {
        let (thread, usage) = (params.get("threadId").as_str(), params.get("tokenUsage"));
        let is_own = thread.is_empty() || thread == self.thread;
        let is_old = is_own && self.turn.is_empty();
        let spent = self.meter.codex(thread, &self.setup.model, usage, is_old);
        out.events.extend(spent);
        if is_own {
            out.events.extend(context(usage));
        }
    }

    fn notification(&mut self, method: &str, params: &Value, out: &mut Reply) {
        let delta = || params.get("delta").as_str().to_owned();
        match method {
            "thread/settings/updated" => {
                let is_own = params.get("threadId").as_str() == self.thread;
                if is_own {
                    self.meter.serve(params.at("threadSettings.serviceTier"));
                }
            }
            "turn/started" => {
                params.at("turn.id").as_str().clone_into(&mut self.turn);
                if std::mem::take(&mut self.stop_asked) {
                    let line = self.stop_line();
                    out.line(&line);
                }
            }
            "turn/completed" => self.turn_ended(params.get("turn"), out),
            "item/agentMessage/delta" => out.event(Event::Text(delta())),
            "item/reasoning/summaryTextDelta" => out.event(Event::Thought(delta())),
            "item/started" | "item/completed" => {
                self.remember_change(params.get("item"));
                if let Some(tool) = tool(params.get("item"), method == "item/completed") {
                    out.event(Event::Tool(tool));
                }
            }
            "thread/tokenUsage/updated" => self.usage(params, out),
            _ => {}
        }
    }

    fn question(&mut self, v: &Value, out: &mut Reply) {
        let params = v.get("params");
        let mut leaves = true;
        let (kind, unnamed, about) = match v.get("method").as_str() {
            "item/commandExecution/requestApproval" => {
                let command = params.get("command").as_str().to_owned();
                (Kind::Run, "Run a command", command)
            }
            "item/fileChange/requestApproval" => {
                let id = params.get("itemId").as_str();
                let change = self.changes.iter().find(|(change, ..)| change == id);
                // Room to write in for the rest of the session is more.
                let is_all = params.get("grantRoot").is_null();
                leaves = !change.is_some_and(|(.., stays)| *stays && is_all);
                let files = change.map(|(_, files, _)| files.clone());
                (Kind::Edit, "Change files", files.unwrap_or_default())
            }
            _ => return out.line(&refusal(v.get("id"))),
        };
        let title = if about.is_empty() {
            unnamed.to_owned()
        } else {
            first_line(&about, 200)
        };
        let id = v.get("id").to_string();
        // An id used again is a new question: the old one is not answered.
        self.open.retain(|(open, _)| *open != id);
        self.open.push((id.clone(), v.get("id").clone()));
        let access = self.setup.access;
        let is_edit = access == Access::Edits && passes_unasked(access as u8, kind as u8, leaves);
        // With a host or a folder to be opened it is no mere read.
        let more = more(params);
        if is_edit || more.is_empty() && only_reads(params) {
            out.lines.extend(self.answer(&id, Answer::Once).lines);
            return;
        }
        out.event(Event::Ask(Question {
            id,
            kind,
            title,
            detail: detail(about, params, more),
            lasting: true,
        }));
    }

    fn remember_change(&mut self, item: &Value) {
        let changes = item.get("changes").items().iter();
        let changes = changes.map(|c| change::of_codex(&self.setup.folder, c));
        let files = changes.collect::<Vec<_>>().join("\n");
        if !files.is_empty() {
            let id = item.get("id").as_str();
            let stays = !places::leave(&self.setup.folder, &places::named(item.get("changes")));
            self.changes.retain(|(change, ..)| change != id);
            self.changes.push((id.to_owned(), files, stays));
        }
    }

    fn stop_line(&mut self) -> Value {
        let id = self.next();
        let body = [
            ("threadId", self.thread.as_str().into()),
            ("turnId", self.turn.as_str().into()),
        ];
        call(id, "turn/interrupt", Value::object(body))
    }
}

/// How full the context is; `None` when the model has no stated limit.
fn context(usage: &Value) -> Option<Event> {
    let used = usage.at("last.totalTokens").as_u64()?;
    let size = usage.get("modelContextWindow").as_u64()?;
    Some(Event::Context(used, size))
}

impl Wire for Codex {
    fn command(&self) -> Vec<String> {
        vec!["codex".to_owned(), "app-server".to_owned()]
    }

    fn greet(&mut self) -> Reply {
        let mut out = Reply::default();
        let client = Value::object([
            ("name", "dot".into()),
            ("title", "dot ai".into()),
            ("version", crate::cli::version().into()),
        ]);
        out.line(&call(
            HELLO,
            "initialize",
            Value::object([("clientInfo", client)]),
        ));
        out
    }

    fn read(&mut self, line: &str) -> Reply {
        let mut out = Reply::default();
        let Some(v) = Value::parse(line) else {
            return out;
        };
        let method = v.get("method").as_str();
        match (method, v.get("id").is_null()) {
            ("", _) => self.response(&v, &mut out),
            (_, true) => self.notification(method, v.get("params"), &mut out),
            (_, false) => self.question(&v, &mut out),
        }
        out
    }

    fn prompt(&mut self, text: &str) -> Reply {
        let mut out = Reply::default();
        if self.thread.is_empty() {
            self.waiting.push(text.to_owned());
        } else {
            let line = self.turn_line(text);
            out.line(&line);
        }
        out
    }

    fn answer(&mut self, id: &str, answer: Answer) -> Reply {
        let mut out = Reply::default();
        let Some(at) = self.open.iter().position(|(open, _)| open == id) else {
            return out;
        };
        let (_, id) = self.open.remove(at);
        let decision = match answer {
            Answer::Once => "accept",
            Answer::Session => "acceptForSession",
            Answer::Decline => "decline",
        };
        let result = Value::object([("decision", decision.into())]);
        out.line(&Value::object([("id", id), ("result", result)]));
        out
    }

    fn stop(&mut self) -> Reply {
        let mut out = Reply::default();
        self.waiting.clear();
        if self.turn.is_empty() {
            self.stop_asked = true;
        } else {
            let line = self.stop_line();
            out.line(&line);
        }
        out
    }

    fn compact(&mut self) -> Reply {
        let mut out = Reply::default();
        if !self.thread.is_empty() {
            let id = self.next();
            let body = Value::object([("threadId", self.thread.as_str().into())]);
            out.line(&call(id, "thread/compact/start", body));
        }
        out
    }

    fn steers(&self) -> bool {
        true
    }
}

fn call(id: u64, method: &str, params: Value) -> Value {
    Value::object([
        ("id", id.into()),
        ("method", method.into()),
        ("params", params),
    ])
}

fn refusal(id: &Value) -> Value {
    let error = Value::object([
        ("code", Value::Number("-32601".to_owned())),
        ("message", "dot does not offer this".into()),
    ]);
    Value::object([("id", id.clone()), ("error", error)])
}

/// What a question says of itself on every computer.
const USUAL: [(&str, &str); 2] = [("kind", "command"), ("environmentId", "local")];

/// What a question says that is only for the protocol, or shown already.
const NOT_SHOWN: [&str; 12] = [
    "threadId",
    "turnId",
    "itemId",
    "approvalId",
    "startedAtMs",
    "command",
    "cwd",
    "reason",
    "commandActions",
    "availableDecisions",
    // Offers for lasting rules, which dot does not take up.
    "proposedExecpolicyAmendment",
    "proposedNetworkPolicyAmendments",
];

/// All that would be allowed: what it is about, where, why, and whatever else
/// comes with it, such as a folder or a host to be opened.
fn detail(about: String, params: &Value, more: Vec<String>) -> String {
    let text = |key| params.get(key).as_str().to_owned();
    let mut lines = vec![about, text("cwd"), text("reason")];
    lines.extend(more);
    lines.retain(|line| !line.trim().is_empty());
    lines.join("\n")
}

/// What comes with a question and is not usual.
fn more(params: &Value) -> Vec<String> {
    let mut lines = Vec::new();
    for (key, value) in params.members() {
        let is_usual = USUAL.contains(&(key.as_str(), value.as_str()));
        if !NOT_SHOWN.contains(&key.as_str()) && !value.is_null() && !is_usual {
            let value = match value {
                Value::String(s) => s.clone(),
                other => other.to_string(),
            };
            lines.push(format!("{key}: {value}"));
        }
    }
    lines
}

/// The files an item changes.
fn files_of(item: &Value) -> Vec<&str> {
    let changes = item.get("changes").items().iter();
    changes.map(|c| c.get("path").as_str()).collect()
}

fn models(list: &Value, out: &mut Reply) {
    let shown = list.items().iter().filter(|m| !m.get("hidden").is_true());
    let read = |m: &Value| Model {
        id: m.get("model").as_str().to_owned(),
        name: m.get("displayName").as_str().to_owned(),
    };
    let models: Vec<Model> = shown.map(read).collect();
    if !models.is_empty() {
        out.event(Event::Models(models));
    }
}

/// The tool call in an item, if it is one.
fn tool(item: &Value, ended: bool) -> Option<Tool> {
    let text = |key| item.get(key).as_str();
    let (kind, title, output) = match text("type") {
        "commandExecution" => (
            Kind::Run,
            text("command").to_owned(),
            text("aggregatedOutput"),
        ),
        "fileChange" => (Kind::Edit, files_of(item).join(", "), ""),
        "mcpToolCall" => (
            Kind::Other,
            format!("{}: {}", text("server"), text("tool")),
            "",
        ),
        "webSearch" => (Kind::Fetch, format!("Search: {}", text("query")), ""),
        _ => return None,
    };
    let progress = match (text("status"), ended) {
        ("failed" | "declined", _) => Progress::Failed,
        (_, true) => Progress::Done,
        (_, false) => Progress::Running,
    };
    let title = first_line(&title, 200);
    Some(Tool {
        id: text("id").to_owned(),
        kind,
        title,
        output: output.to_owned(),
        progress,
    })
}

mod reads;
#[cfg(test)]
mod tests;
