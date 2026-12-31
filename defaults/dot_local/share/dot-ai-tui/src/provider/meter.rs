// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a session costs while it runs. Claude Code and Codex say after each
//! call of the model how many tokens it took; the list prices make that a
//! cost at once, and Claude's own sum at the end of a turn corrects it.

use super::Event;
use crate::json::Value;
use crate::limit::millionths;
use crate::prices::{Tokens, Vendor, price_of};
use std::collections::HashMap;

/// The cost of a session so far.
#[derive(Debug, Default)]
pub(super) struct Meter {
    /// In dollars.
    total: f64,
    /// What was told of it, in millionths of a dollar.
    told: u64,
    /// The agent's own sum when this run began, once it is known.
    base: Option<f64>,
    /// Claude's calls of the model in this turn, by the message's id.
    calls: HashMap<String, Call>,
    /// The call that is being streamed.
    current: String,
    /// The tokens of each Codex thread so far: an agent has helpers.
    threads: HashMap<String, Tokens>,
    /// Codex's faster service, "" for the usual one.
    tier: String,
}

/// How many times the list price `tier` costs, when that is known
/// (developers.openai.com/api/docs/pricing, read 2026-12-30).
fn times(tier: &str, model: &str) -> Option<f64> {
    match tier {
        "" | "default" | "auto" | "standard" => Some(1.0),
        "fast" | "priority" if model == "gpt-5.5" => Some(2.5),
        "fast" | "priority" => Some(2.0),
        _ => None,
    }
}

#[derive(Debug, Default)]
struct Call {
    model: String,
    tokens: Tokens,
    surcharge: f64,
    cost: f64,
}

fn count(v: &Value, key: &str) -> i64 {
    let count = v.get(key).as_u64().unwrap_or_default();
    i64::try_from(count).unwrap_or(i64::MAX)
}

/// The later word on a message has all its output, and may leave out the
/// input.
fn claude_tokens(usage: &Value, so_far: &Tokens) -> Tokens {
    let known = so_far.cache_write_5m + so_far.cache_write_1h;
    let written = count(usage, "cache_creation_input_tokens").max(known);
    // Only the first word says how long the cache is kept.
    let long = count(usage.get("cache_creation"), "ephemeral_1h_input_tokens");
    let long = long.max(so_far.cache_write_1h).min(written);
    Tokens {
        input: count(usage, "input_tokens").max(so_far.input),
        cache_write_5m: written - long,
        cache_write_1h: long,
        cache_read: count(usage, "cache_read_input_tokens").max(so_far.cache_read),
        output: count(usage, "output_tokens").max(so_far.output),
    }
}

impl Meter {
    /// A line of Claude Code's, also one of a helper's.
    pub fn claude(&mut self, line: &Value) -> Option<Event> {
        let (message, is_streamed) = match line.get("type").as_str() {
            "assistant" => (line.get("message"), false),
            "stream_event" => match line.at("event.type").as_str() {
                "message_start" => (line.at("event.message"), true),
                "message_delta" => {
                    let id = self.current.clone();
                    return self.call(&id, "", line.at("event.usage"));
                }
                _ => return None,
            },
            _ => return None,
        };
        let id = message.get("id").as_str();
        if is_streamed {
            id.clone_into(&mut self.current);
        }
        self.call(id, message.get("model").as_str(), message.get("usage"))
    }

    fn call(&mut self, id: &str, model: &str, usage: &Value) -> Option<Event> {
        // Claude Code's own words have this model, and cost nothing.
        if id.is_empty() || model == "<synthetic>" || usage.is_null() {
            return None;
        }
        let call = self.calls.entry(id.to_owned()).or_default();
        if !model.is_empty() {
            model.clone_into(&mut call.model);
        }
        call.tokens = claude_tokens(usage, &call.tokens);
        let speed = if usage.get("speed").as_str() == "fast" {
            2.0
        } else {
            1.0
        };
        let place = if usage.get("inference_geo").as_str() == "us" {
            1.1
        } else {
            1.0
        };
        call.surcharge = call.surcharge.max(speed * place);
        let cost = price_of(Vendor::Claude, &call.model, &call.tokens, call.surcharge);
        let Some(cost) = cost else {
            return Some(Event::Spent(None));
        };
        self.total += cost - std::mem::replace(&mut call.cost, cost);
        self.tell()
    }

    /// The agent's own sum for the session, which is right. A session gone on
    /// with may have cost something before: then the first sum tells only
    /// where to count from.
    pub fn sum(&mut self, dollars: &Value, is_new: bool) -> Option<Event> {
        self.calls.clear();
        let sum = dollars.as_f64()?;
        let first = if is_new { 0.0 } else { sum - self.total };
        self.total = sum - *self.base.get_or_insert(first);
        Some(self.tell().unwrap_or(Event::Spent(Some(0))))
    }

    /// The service that Codex uses from now on.
    pub fn serve(&mut self, tier: &Value) {
        tier.as_str().clone_into(&mut self.tier);
    }

    /// The tokens of a Codex thread. What a thread gone on with had used
    /// before is not counted: `is_old` of one that has not worked here yet.
    pub fn codex(
        &mut self,
        thread: &str,
        model: &str,
        usage: &Value,
        is_old: bool,
    ) -> Option<Event> {
        let tokens = |v: &Value| {
            let cached = count(v, "cachedInputTokens");
            let written = count(v, "cacheWriteInputTokens");
            Tokens {
                input: (count(v, "inputTokens") - cached - written).max(0),
                cache_write_5m: written,
                cache_read: cached,
                output: count(v, "outputTokens"),
                ..Tokens::default()
            }
        };
        let all = tokens(usage.get("total"));
        let Some(before) = self.threads.insert(thread.to_owned(), all) else {
            let last = if is_old {
                Tokens::default()
            } else {
                tokens(usage.get("last"))
            };
            return self.grown(model, &last);
        };
        let mut grown = all;
        grown.subtract(&before);
        self.grown(model, &grown)
    }

    fn grown(&mut self, model: &str, tokens: &Tokens) -> Option<Event> {
        if tokens.prompt() + tokens.output <= 0 {
            return None;
        }
        let times = times(&self.tier, model);
        let Some(cost) = times.and_then(|t| price_of(Vendor::Codex, model, tokens, t)) else {
            return Some(Event::Spent(None));
        };
        self.total += cost;
        self.tell()
    }

    /// What was not told yet. After an estimate that was too high nothing is,
    /// until the cost has caught up.
    fn tell(&mut self) -> Option<Event> {
        let more = millionths(self.total).checked_sub(self.told)?;
        self.told += more;
        (more > 0).then_some(Event::Spent(Some(more)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn spent(meter: &mut Meter, line: &str) -> Option<u64> {
        match meter.claude(&Value::parse(line).unwrap()) {
            Some(Event::Spent(more)) => Some(more.unwrap_or(u64::MAX)),
            _ => None,
        }
    }

    const START: &str = r#"{"type":"stream_event","event":{"type":"message_start","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":1000,"cache_creation_input_tokens":3000,"cache_creation":{"ephemeral_1h_input_tokens":1000},"cache_read_input_tokens":10000,"output_tokens":1}}}}"#;
    const WHOLE: &str = r#"{"type":"assistant","message":{"id":"m1","model":"claude-opus-5-6","usage":{"input_tokens":1000,"output_tokens":1}}}"#;
    const DELTA: &str = r#"{"type":"stream_event","event":{"type":"message_delta","usage":{"output_tokens":1000}}}"#;

    #[test]
    fn a_call_of_claude_is_counted_once_however_often_it_is_told() {
        let mut meter = Meter::default();
        // 1000 at $4, 2000 at $5, 1000 at $8, 10,000 at $0.20, 1 at $20.
        assert_eq!(spent(&mut meter, START), Some(24_020));
        assert_eq!(spent(&mut meter, WHOLE), None);
        assert_eq!(spent(&mut meter, DELTA), Some(19_980));
        assert_eq!(spent(&mut meter, WHOLE), None);
        let helper = r#"{"type":"assistant","parent_tool_use_id":"t","message":{"id":"m2","model":"claude-haiku-5-5","usage":{"input_tokens":1000,"speed":"fast","inference_geo":"us"}}}"#;
        assert_eq!(spent(&mut meter, helper), Some(220), "a helper costs too");
    }

    #[test]
    fn what_costs_nothing_or_has_no_price_says_so() {
        let mut meter = Meter::default();
        for line in [
            r#"{"type":"user"}"#,
            r#"{"type":"stream_event","event":{"type":"content_block_delta"}}"#,
            r#"{"type":"assistant","message":{"id":"m","model":"<synthetic>","usage":{}}}"#,
            r#"{"type":"assistant","message":{"id":"m","model":"claude-opus-5-6"}}"#,
            DELTA,
        ] {
            assert_eq!(spent(&mut meter, line), None, "{line}");
        }
        let unknown =
            r#"{"type":"assistant","message":{"id":"m","model":"new","usage":{"input_tokens":1}}}"#;
        assert_eq!(
            meter.claude(&Value::parse(unknown).unwrap()),
            Some(Event::Spent(None))
        );
    }

    #[test]
    fn the_agents_own_sum_corrects_the_estimate() {
        let sum = |meter: &mut Meter, usd: f64, is_new| {
            meter.sum(&Value::parse(&usd.to_string()).unwrap(), is_new)
        };
        let mut meter = Meter::default();
        spent(&mut meter, START);
        assert_eq!(
            sum(&mut meter, 0.05, true),
            Some(Event::Spent(Some(25_980)))
        );
        assert_eq!(sum(&mut meter, 0.05, true), Some(Event::Spent(Some(0))));
        // Too much was told: the next is told once it is more than that.
        spent(&mut meter, START);
        assert_eq!(sum(&mut meter, 0.06, true), Some(Event::Spent(Some(0))));
        assert_eq!(sum(&mut meter, 0.08, true), Some(Event::Spent(Some(5_980))));
        assert_eq!(meter.sum(&Value::Null, true), None);
        // One gone on with: $7 were spent before.
        let mut meter = Meter::default();
        spent(&mut meter, START);
        assert_eq!(sum(&mut meter, 7.0, false), Some(Event::Spent(Some(0))));
        assert_eq!(
            sum(&mut meter, 7.5, false),
            Some(Event::Spent(Some(500_000)))
        );
    }

    #[test]
    fn codex_pays_for_what_its_totals_grew_by() {
        let usage = |total: u64, last: u64| {
            let of = |n: u64| {
                format!(
                    r#"{{"inputTokens":{n},"cachedInputTokens":{},"outputTokens":{n}}}"#,
                    n / 2
                )
            };
            Value::parse(&format!(r#"{{"total":{},"last":{}}}"#, of(total), of(last))).unwrap()
        };
        let mut meter = Meter::default();
        let model = "gpt-5.6-sol";
        let mut told =
            |thread, total, last, is_old| meter.codex(thread, model, &usage(total, last), is_old);
        // 1000 of it: 500 at $5, 500 at $0.50, 1000 at $30.
        let thousand = Some(Event::Spent(Some(32_750)));
        assert_eq!(told("a", 9000, 1000, true), None, "spent another day");
        assert_eq!(told("a", 10_000, 1000, false), thousand);
        assert_eq!(told("a", 10_000, 1000, false), None, "told again");
        assert_eq!(told("helper", 1000, 1000, false), thousand);
        for (tier, cost) in [
            ("priority", Some(65_500)),
            ("ultrafast", None),
            ("", Some(32_750)),
        ] {
            let mut meter = Meter::default();
            meter.serve(&Value::from(tier));
            let told = meter.codex("a", model, &usage(1000, 1000), false);
            assert_eq!(told, Some(Event::Spent(cost)), "{tier}");
        }
        assert_eq!(times("fast", "gpt-5.5"), Some(2.5));
        let more = meter.codex("b", "new", &usage(10, 10), false);
        assert_eq!(more, Some(Event::Spent(None)));
    }
}
