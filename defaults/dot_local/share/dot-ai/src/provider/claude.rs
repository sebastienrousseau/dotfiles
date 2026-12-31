// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Claude Code: JSON lines both ways, with its questions as control requests.

use super::meter::Meter;
use super::{
    Access, Answer, Event, Kind, Model, Outcome, Progress, Question, Reply, Setup, Tool, Wire,
    change, first_line, own_commands, places, text_of,
};
use crate::decide::passes_unasked;
use crate::json::Value;

/// A session with Claude Code.
pub struct Claude {
    setup: Setup,
    requests: u64,
    /// Whether the message in hand came in pieces: then the whole of it, which
    /// follows, is no news.
    streamed: bool,
    stopping: bool,
    /// The questions open, with what an answer has to give back.
    open: Vec<(String, Value, Value)>,
    meter: Meter,
}

impl Claude {
    /// A session, not yet begun.
    #[must_use]
    pub fn new(setup: Setup) -> Self {
        Self {
            setup,
            requests: 0,
            streamed: false,
            stopping: false,
            open: Vec::new(),
            meter: Meter::default(),
        }
    }

    fn request(&mut self, body: Value) -> Value {
        self.requests += 1;
        Value::object([
            ("type", "control_request".into()),
            ("request_id", format!("dot-{}", self.requests).into()),
            ("request", body),
        ])
    }

    fn message(&mut self, message: &Value, out: &mut Reply) {
        for block in message.get("content").items() {
            match block.get("type").as_str() {
                "text" if !self.streamed => {
                    out.event(Event::Text(block.get("text").as_str().to_owned()));
                }
                "tool_use" => out.event(Event::Tool(tool_started(&self.setup.folder, block))),
                _ => {}
            }
        }
        self.streamed = false;
    }

    fn piece(&mut self, event: &Value, out: &mut Reply) {
        let delta = event.get("delta");
        let text = |key| delta.get(key).as_str().to_owned();
        match delta.get("type").as_str() {
            "text_delta" => {
                self.streamed = true;
                out.event(Event::Text(text("text")));
            }
            "thinking_delta" => out.event(Event::Thought(text("thinking"))),
            _ => {}
        }
    }

    fn question(&mut self, id: &str, request: &Value, out: &mut Reply) {
        if request.get("subtype").as_str() != "can_use_tool" {
            return out.line(&refusal(id, "dot does not offer this"));
        }
        let (name, input) = (request.get("tool_name").as_str(), request.get("input"));
        let lasting = request.get("permission_suggestions");
        // An id used again is a new question: the old one is not answered.
        self.open.retain(|(open, ..)| open != id);
        self.open
            .push((id.to_owned(), input.clone(), lasting.clone()));
        let (access, kind) = (self.setup.access, kind(name));
        let leaves = places::leave(&self.setup.folder, &places::named(input));
        if access == Access::Edits && passes_unasked(access as u8, kind as u8, leaves) {
            out.lines.extend(self.answer(id, Answer::Once).lines);
            return;
        }
        out.event(Event::Ask(Question {
            id: id.to_owned(),
            kind,
            title: title(&self.setup.folder, name, input),
            detail: change::input(&self.setup.folder, kind, input),
            lasting: !lasting.items().is_empty(),
        }));
    }

    /// What the agent itself says and does.
    fn talk(&mut self, v: &Value, out: &mut Reply) {
        match v.get("type").as_str() {
            "stream_event" => self.piece(v.get("event"), out),
            "assistant" => self.message(v.get("message"), out),
            "user" => tool_results(v.at("message.content"), out),
            _ => {}
        }
    }

    fn result(&mut self, v: &Value, out: &mut Reply) {
        let is_new = self.setup.session.is_empty();
        let sum = self.meter.sum(v.get("total_cost_usd"), is_new);
        out.events.extend(sum);
        let outcome = if self.stopping {
            Outcome::Stopped
        } else if v.get("is_error").is_true() || v.get("subtype").as_str().starts_with("error") {
            let said = [
                v.get("result").as_str().to_owned(),
                text_of(v.get("errors")),
            ];
            let why = said.into_iter().find(|s| !s.is_empty());
            Outcome::Failed(why.unwrap_or_else(|| v.get("subtype").as_str().replace('_', " ")))
        } else {
            Outcome::Finished
        };
        self.stopping = false;
        self.streamed = false;
        self.open.clear();
        out.event(Event::Done(outcome));
    }
}

impl Wire for Claude {
    fn command(&self) -> Vec<String> {
        let mode = match self.setup.access {
            // Its own mode for edits runs some commands unasked too.
            Access::Supervised | Access::Edits => "manual",
            Access::Auto => "auto",
            Access::Full => "bypassPermissions",
        };
        let fixed = "claude --print --verbose --input-format stream-json \
             --output-format stream-json --include-partial-messages \
             --permission-prompt-tool stdio --permission-mode";
        let mut words: Vec<String> = fixed.split_whitespace().map(str::to_owned).collect();
        words.push(mode.to_owned());
        for (option, value) in [
            ("--model", &self.setup.model),
            ("--resume", &self.setup.session),
        ] {
            if !value.is_empty() {
                words.extend([option.to_owned(), value.clone()]);
            }
        }
        words
    }

    fn greet(&mut self) -> Reply {
        let mut out = Reply::default();
        let line = self.request(Value::object([("subtype", "initialize".into())]));
        out.line(&line);
        out
    }

    fn read(&mut self, line: &str) -> Reply {
        let mut out = Reply::default();
        let Some(v) = Value::parse(line) else {
            return out;
        };
        out.events.extend(self.meter.claude(&v));
        // What a helper of the agent's says is the helper's own talk.
        if v.get("parent_tool_use_id").is_null() {
            self.talk(&v, &mut out);
        }
        match v.get("type").as_str() {
            "system" => begun(&v, &mut out),
            "control_request" => {
                self.question(v.get("request_id").as_str(), v.get("request"), &mut out);
            }
            "control_cancel_request" => {
                let id = v.get("request_id").as_str();
                self.open.retain(|(open, ..)| open != id);
                out.event(Event::Withdrawn(id.to_owned()));
            }
            "control_response" => {
                models(v.at("response.response.models"), &mut out);
                commands(v.at("response.response.commands"), &mut out);
            }
            "result" => self.result(&v, &mut out),
            _ => {}
        }
        out
    }

    fn prompt(&mut self, text: &str) -> Reply {
        let mut out = Reply::default();
        out.line(&Value::object([
            ("type", "user".into()),
            (
                "message",
                Value::object([("role", "user".into()), ("content", text.into())]),
            ),
            ("parent_tool_use_id", Value::Null),
        ]));
        out
    }

    fn answer(&mut self, id: &str, answer: Answer) -> Reply {
        let mut out = Reply::default();
        let Some(at) = self.open.iter().position(|(open, ..)| open == id) else {
            return out;
        };
        let (_, input, lasting) = self.open.remove(at);
        let body = match answer {
            Answer::Decline => Value::object([
                ("behavior", "deny".into()),
                ("message", "The user declined this.".into()),
            ]),
            Answer::Once => Value::object([("behavior", "allow".into()), ("updatedInput", input)]),
            Answer::Session => Value::object([
                ("behavior", "allow".into()),
                ("updatedInput", input),
                ("updatedPermissions", for_session(&lasting)),
            ]),
        };
        out.line(&response(id, "success", "response", body));
        out
    }

    fn stop(&mut self) -> Reply {
        let mut out = Reply::default();
        self.stopping = true;
        let line = self.request(Value::object([("subtype", "interrupt".into())]));
        out.line(&line);
        out
    }

    fn steers(&self) -> bool {
        true
    }
}

/// The session is there: its name and its model.
fn begun(v: &Value, out: &mut Reply) {
    if v.get("subtype").as_str() == "init" {
        out.event(Event::Session(v.get("session_id").as_str().to_owned()));
        out.event(Event::Model(v.get("model").as_str().to_owned()));
    }
}

fn response(id: &str, subtype: &str, key: &str, body: Value) -> Value {
    let response = Value::object([
        ("subtype", subtype.into()),
        ("request_id", id.into()),
        (key, body),
    ]);
    Value::object([("type", "control_response".into()), ("response", response)])
}

fn refusal(id: &str, why: &str) -> Value {
    response(id, "error", "error", why.into())
}

/// The rules Claude suggests, kept for this session only: "for the session"
/// must not write to the person's settings.
fn for_session(suggestions: &Value) -> Value {
    let kept = suggestions.items().iter().map(|rule| {
        let members = rule.members().iter().map(|(key, value)| {
            let value = if key == "destination" {
                "session".into()
            } else {
                value.clone()
            };
            (key.clone(), value)
        });
        Value::Object(members.collect())
    });
    Value::Array(kept.collect())
}

fn models(list: &Value, out: &mut Reply) {
    let read = |m: &Value| Model {
        id: m.get("value").as_str().to_owned(),
        name: m.get("displayName").as_str().to_owned(),
    };
    if !list.items().is_empty() {
        out.event(Event::Models(list.items().iter().map(read).collect()));
    }
}

fn commands(list: &Value, out: &mut Reply) {
    if !list.items().is_empty() {
        out.event(Event::Commands(own_commands(list)));
    }
}

fn kind(tool: &str) -> Kind {
    match tool {
        "Read" | "Glob" | "Grep" | "LS" => Kind::Read,
        "Edit" | "MultiEdit" | "Write" | "NotebookEdit" => Kind::Edit,
        "Bash" | "BashOutput" | "KillShell" => Kind::Run,
        "WebFetch" | "WebSearch" => Kind::Fetch,
        _ => Kind::Other,
    }
}

/// The input that says most about a call.
const TELLING: [&str; 8] = [
    "command",
    "file_path",
    "notebook_path",
    "pattern",
    "url",
    "query",
    "description",
    "path",
];

fn title(folder: &str, name: &str, input: &Value) -> String {
    let telling = TELLING
        .iter()
        .map(|k| input.get(k).as_str())
        .find(|s| !s.is_empty());
    match (kind(name), telling) {
        (Kind::Edit | Kind::Read, Some(t)) => first_line(change::short(folder, t), 200),
        (Kind::Run, Some(t)) => first_line(t, 200),
        (_, Some(t)) => format!("{name}: {}", first_line(t, 200)),
        (_, None) => name.to_owned(),
    }
}

fn tool_started(folder: &str, block: &Value) -> Tool {
    let name = block.get("name").as_str();
    Tool {
        id: block.get("id").as_str().to_owned(),
        kind: kind(name),
        title: title(folder, name, block.get("input")),
        output: String::new(),
        progress: Progress::Running,
    }
}

fn tool_results(content: &Value, out: &mut Reply) {
    for block in content
        .items()
        .iter()
        .filter(|b| b.get("type").as_str() == "tool_result")
    {
        let failed = block.get("is_error").is_true();
        out.event(Event::Tool(Tool {
            id: block.get("tool_use_id").as_str().to_owned(),
            kind: Kind::Other,
            title: String::new(),
            output: text_of(block.get("content")),
            progress: if failed {
                Progress::Failed
            } else {
                Progress::Done
            },
        }));
    }
}

#[cfg(test)]
mod tests;
