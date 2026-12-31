// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! List prices, per million tokens in USD, for the models whose transcripts
//! `dot ai cost` reads. A cost is what the tokens would cost at these
//! prices: on a subscription it is the API equivalent, not a bill.
//!
//! Claude: the Claude API's first-party rates
//! (platform.claude.com/docs/en/about-claude/pricing, read 2026-12-29). A
//! 5-minute cache write is 1.25x input and a 1-hour one 2x; a cache read is
//! the model's own read price. Fast mode doubles a price, and US-only
//! inference adds 10%. Checked against Claude Code's own cost-state: see the
//! tests. Codex: `OpenAI`'s Standard tier (developers.openai.com/api/docs/pricing,
//! read 2026-12-30); what it writes to the cache is taken for the kind kept
//! 30 minutes, 1.25x input, as Codex does not say which.

use crate::format::float;

/// The tokens of one request, or a sum of them. `input` is the uncached
/// input; cached input is `cache_read`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Tokens {
    /// Input that no cache held.
    pub input: i64,
    /// Input written to the cache for five minutes.
    pub cache_write_5m: i64,
    /// Input written to the cache for an hour.
    pub cache_write_1h: i64,
    /// Input read from the cache.
    pub cache_read: i64,
    /// Output.
    pub output: i64,
}

impl Tokens {
    /// All the input tokens.
    #[must_use]
    pub fn prompt(&self) -> i64 {
        self.input
            .wrapping_add(self.cache_write_5m)
            .wrapping_add(self.cache_write_1h)
            .wrapping_add(self.cache_read)
    }

    /// Adds `more`. A transcript can hold any number, so a sum may wrap; it
    /// never stops the report.
    pub fn add(&mut self, more: &Self) {
        self.combine(more, i64::wrapping_add);
    }

    /// Takes `less` away.
    pub fn subtract(&mut self, less: &Self) {
        self.combine(less, i64::wrapping_sub);
    }

    fn combine(&mut self, other: &Self, with: fn(i64, i64) -> i64) {
        let join = |to: &mut i64, more: i64| *to = with(*to, more);
        join(&mut self.input, other.input);
        join(&mut self.cache_write_5m, other.cache_write_5m);
        join(&mut self.cache_write_1h, other.cache_write_1h);
        join(&mut self.cache_read, other.cache_read);
        join(&mut self.output, other.output);
    }
}

/// The rates for input, output and input read from the cache.
type Rates = (f64, f64, f64);

/// One model's rates, and those of a request whose prompt is over a number
/// of tokens.
type Price = (&'static str, Rates, Option<(i64, Rates)>);

const CLAUDE: [Price; 23] = [
    ("claude-fable-5-2", (8.0, 40.0, 0.20), None),
    ("claude-mythos-5-2", (8.0, 40.0, 0.20), None),
    ("claude-opus-5-6", (4.0, 20.0, 0.20), None),
    ("claude-sonnet-5-6", (2.0, 10.0, 0.10), None),
    ("claude-fable-5-1", (10.0, 50.0, 0.25), None),
    ("claude-mythos-5-1", (10.0, 50.0, 0.25), None),
    ("claude-fable-5", (10.0, 50.0, 1.0), None),
    ("claude-mythos-5", (10.0, 50.0, 1.0), None),
    ("claude-opus-5-5", (4.0, 20.0, 0.20), None),
    ("claude-opus-5", (5.0, 25.0, 0.50), None),
    ("claude-opus-4-8", (5.0, 25.0, 0.50), None),
    ("claude-opus-4-7", (5.0, 25.0, 0.50), None),
    ("claude-opus-4-6", (5.0, 25.0, 0.50), None),
    ("claude-opus-4-5", (5.0, 25.0, 0.50), None),
    ("claude-opus-4-1", (15.0, 75.0, 1.50), None),
    ("claude-opus-4", (15.0, 75.0, 1.50), None),
    ("claude-sonnet-5-5", (2.0, 10.0, 0.10), None),
    ("claude-sonnet-5", (2.0, 10.0, 0.20), None),
    ("claude-sonnet-4-6", (3.0, 15.0, 0.30), None),
    ("claude-sonnet-4-5", (3.0, 15.0, 0.30), None),
    ("claude-sonnet-4", (3.0, 15.0, 0.30), None),
    (
        "claude-haiku-5-5",
        (0.10, 0.50, 0.01),
        Some((100_000, (0.50, 2.50, 0.05))),
    ),
    ("claude-haiku-4-5", (1.0, 5.0, 0.10), None),
];

/// The model, its input, output and cache read; a prompt over 272,000 tokens
/// costs twice the input and one and a half times the output.
const fn openai(model: &'static str, input: f64, output: f64, read: f64) -> Price {
    let long = (input * 2.0, output * 1.5, read * 2.0);
    (model, (input, output, read), Some((272_000, long)))
}

const CODEX: [Price; 21] = [
    openai("gpt-6.3-astra", 8.0, 40.0, 0.4),
    openai("gpt-6.2-astra", 8.0, 40.0, 0.4),
    openai("gpt-6.2-sol", 2.0, 10.0, 0.1),
    openai("gpt-6.1-sol", 2.0, 10.0, 0.1),
    openai("gpt-6.1-terra", 1.0, 5.0, 0.05),
    openai("gpt-6-astra", 10.0, 50.0, 1.0),
    openai("gpt-6-sol", 2.0, 10.0, 0.2),
    openai("gpt-6-luna", 0.1, 0.5, 0.01),
    openai("gpt-5.6-sol", 5.0, 30.0, 0.5),
    openai("gpt-5.6-terra", 2.0, 12.0, 0.2),
    openai("gpt-5.6-luna", 0.2, 1.2, 0.02),
    openai("gpt-5.5", 5.0, 30.0, 0.5),
    openai("gpt-5.4", 2.5, 15.0, 0.25),
    ("gpt-5.4-mini", (0.75, 4.50, 0.075), None),
    ("gpt-5.4-nano", (0.20, 1.25, 0.02), None),
    ("gpt-5.3-codex", (1.75, 14.0, 0.175), None),
    ("gpt-5.2", (1.75, 14.0, 0.175), None),
    ("gpt-5.1", (1.25, 10.0, 0.125), None),
    ("gpt-5", (1.25, 10.0, 0.125), None),
    ("gpt-5-mini", (0.25, 2.0, 0.025), None),
    ("gpt-5-nano", (0.05, 0.40, 0.005), None),
];

/// Whose prices apply.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Vendor {
    /// Anthropic's.
    Claude,
    /// `OpenAI`'s.
    Codex,
}

/// `model` without a release date at its end (`claude-haiku-4-5-20251001`).
fn undated(model: &str) -> &str {
    let is_date =
        |d: &str| d.len() == 8 && d.starts_with("20") && d.bytes().all(|b| b.is_ascii_digit());
    match model.rsplit_once('-') {
        Some((name, date)) if is_date(date) => name,
        _ => model,
    }
}

/// What one request's tokens cost on `model`, or `None` when the model has no
/// price. `surcharge` multiplies it (fast mode, US-only inference).
#[must_use]
pub fn price_of(vendor: Vendor, model: &str, tokens: &Tokens, surcharge: f64) -> Option<f64> {
    let table: &[Price] = match vendor {
        Vendor::Claude => &CLAUDE,
        Vendor::Codex => &CODEX,
    };
    let name = undated(model.trim());
    let (_, rates, long) = table.iter().find(|(known, ..)| *known == name)?;
    let (input, output, read) = match long {
        Some((over, rates)) if tokens.prompt() > *over => *rates,
        _ => *rates,
    };
    let usd = float(tokens.input) * input
        + float(tokens.cache_write_5m) * input * 1.25
        + float(tokens.cache_write_1h) * input * 2.0
        + float(tokens.cache_read) * read
        + float(tokens.output) * output;
    Some(usd / 1e6 * surcharge)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn near(want: f64, got: Option<f64>, what: &str) {
        let got = got.unwrap_or(f64::NAN);
        assert!((want - got).abs() < 1e-9, "{what}: want {want}, got {got}");
    }

    fn tokens(input: i64, short: i64, long: i64, read: i64, output: i64) -> Tokens {
        Tokens {
            input,
            cache_write_5m: short,
            cache_write_1h: long,
            cache_read: read,
            output,
        }
    }

    /// Claude Code's own cost-state for one turn each of Haiku 5.5 (2.1.319)
    /// and Sonnet 5.5.
    #[test]
    fn a_turn_costs_what_claude_code_says_it_cost() {
        let turn = tokens(2, 0, 20_454, 11_383, 4);
        near(
            0.004_206_83,
            price_of(Vendor::Claude, "claude-haiku-5-5", &turn, 1.0),
            "haiku",
        );
        let turn = tokens(2, 0, 27_101, 11_334, 6223);
        near(
            0.171_771_4,
            price_of(Vendor::Claude, "claude-sonnet-5-5", &turn, 1.0),
            "sonnet",
        );
    }

    #[test]
    fn each_claude_model_has_its_own_cache_price() {
        const M: i64 = 1_000_000;
        for (model, used, want) in [
            ("claude-sonnet-5-5", tokens(0, M, 0, 0, 0), 2.5),
            ("claude-sonnet-5-5", tokens(0, 0, M, 0, 0), 4.0),
            ("claude-fable-5-1", tokens(0, 0, 0, M, 0), 0.25),
            ("claude-fable-5-2", tokens(M, 0, 0, 0, M), 48.0),
            ("claude-mythos-5-2", tokens(0, M, M, M, 0), 26.2),
            ("claude-opus-5-6", tokens(M, 0, 0, M, M), 24.2),
            ("claude-sonnet-5-6", tokens(M, 0, 0, M, M), 12.1),
            ("claude-opus-5-5", tokens(0, 0, 0, M, 0), 0.2),
            ("claude-sonnet-5-5", tokens(0, 0, 0, M, 0), 0.1),
            ("claude-sonnet-5", tokens(0, 0, 0, M, 0), 0.2),
            ("claude-opus-4-1", tokens(M, 0, 0, 0, M), 90.0),
            ("claude-fable-5", tokens(0, 0, 0, M, 0), 1.0),
            ("claude-sonnet-4-6", tokens(M, 0, 0, 0, M), 18.0),
            (" claude-haiku-4-5-20251001 ", tokens(M, 0, 0, 0, M), 6.0),
        ] {
            near(want, price_of(Vendor::Claude, model, &used, 1.0), model);
        }
    }

    #[test]
    fn a_long_prompt_costs_more_from_the_first_token_over_the_limit() {
        let long = tokens(1000, 0, 0, 100_000, 1_000_000);
        near(
            2.5055,
            price_of(Vendor::Claude, "claude-haiku-5-5", &long, 1.0),
            "over 100K",
        );
        let edge = tokens(100_000, 0, 0, 0, 0);
        near(
            0.01,
            price_of(Vendor::Claude, "claude-haiku-5-5", &edge, 1.0),
            "at 100K",
        );
        let long = tokens(1000, 0, 0, 272_000, 1_000_000);
        near(
            45.282,
            price_of(Vendor::Codex, "gpt-5.5", &long, 1.0),
            "over 272K",
        );
        let short = tokens(100_000, 0, 0, 100_000, 1_000_000);
        near(
            30.55,
            price_of(Vendor::Codex, "gpt-5.5", &short, 1.0),
            "under 272K",
        );
    }

    #[test]
    fn a_surcharge_multiplies_the_price() {
        let used = tokens(1_000_000, 0, 0, 0, 1_000_000);
        near(
            48.0,
            price_of(Vendor::Claude, "claude-opus-5-5", &used, 2.0),
            "fast",
        );
        near(
            26.4,
            price_of(Vendor::Claude, "claude-opus-5-5", &used, 1.1),
            "US only",
        );
    }

    #[test]
    fn each_codex_model_has_a_price() {
        let used = tokens(100_000, 0, 0, 100_000, 100_000);
        for (model, want) in [
            ("gpt-6.3-astra", 4.84),
            ("gpt-6.2-astra", 4.84),
            ("gpt-6.2-sol", 1.21),
            ("gpt-6.1-sol", 1.21),
            ("gpt-6.1-terra", 0.605),
            ("gpt-6-astra", 6.1),
            ("gpt-6-sol", 1.22),
            ("gpt-6-luna", 0.061),
            ("gpt-5.6-sol", 3.55),
            ("gpt-5.5", 3.55),
            ("gpt-5.6-terra", 1.42),
            ("gpt-5.6-luna", 0.142),
            ("gpt-5.4", 1.775),
            ("gpt-5.4-mini", 0.5325),
            ("gpt-5.4-nano", 0.147),
            ("gpt-5.3-codex", 1.5925),
            ("gpt-5.2", 1.5925),
            ("gpt-5.1", 1.1375),
            ("gpt-5", 1.1375),
            ("gpt-5-mini", 0.2275),
            ("gpt-5-nano", 0.0455),
        ] {
            near(want, price_of(Vendor::Codex, model, &used, 1.0), model);
        }
    }

    #[test]
    fn a_long_prompt_to_codex_costs_more_and_so_does_its_cache() {
        let over = tokens(272_001, 0, 0, 0, 1_000_000);
        let want = 0.544_002 + 7.5;
        near(
            want,
            price_of(Vendor::Codex, "gpt-6.1-terra", &over, 1.0),
            "long",
        );
        let kept = tokens(0, 100_000, 0, 0, 0);
        near(
            0.125,
            price_of(Vendor::Codex, "gpt-6.1-terra", &kept, 1.0),
            "kept",
        );
    }

    #[test]
    fn a_model_nobody_listed_has_no_price() {
        let used = tokens(1, 0, 0, 0, 0);
        for model in [
            "",
            "claude-opus-9",
            "claude-opus-5-5x",
            "gpt-5.5",
            "claude-opus-5-5-2025100",
        ] {
            assert_eq!(price_of(Vendor::Claude, model, &used, 1.0), None, "{model}");
        }
        for model in ["gpt-5.5x", "gpt-9", "claude-opus-5-5", "gpt-5.5-19991231"] {
            assert_eq!(price_of(Vendor::Codex, model, &used, 1.0), None, "{model}");
        }
    }

    #[test]
    fn a_sum_too_large_to_hold_stops_nothing() {
        let mut sum = tokens(i64::MAX, 1, 0, 0, 0);
        sum.add(&tokens(1, 0, 0, 0, 0));
        assert_eq!(sum.input, i64::MIN);
        sum.subtract(&tokens(1, 0, 0, 0, 0));
        assert_eq!((sum.input, sum.prompt()), (i64::MAX, i64::MIN));
    }
}
