// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! What a thread may use before its agent is stopped: money, time at work,
//! and steps. A step is one call of a tool, which every agent has.

use crate::decide;
use crate::json::Value;

/// How much money, in millionths of a US dollar; how long, in seconds; and
/// how many steps. In a limit, 0 is none.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Amounts {
    /// Millionths of a US dollar.
    pub money: u64,
    /// Seconds at work.
    pub seconds: u64,
    /// Calls of tools.
    pub steps: u64,
}

impl Amounts {
    /// Whether nothing is limited, or was used.
    #[must_use]
    pub fn is_none(self) -> bool {
        self == Self::default()
    }

    /// The first of these limits that `used` has reached, in words.
    #[must_use]
    pub fn reached(self, used: Self) -> Option<String> {
        if decide::is_reached(used.money, self.money) {
            Some(dollars(self.money))
        } else if decide::is_reached(used.seconds, self.seconds) {
            Some(duration(self.seconds))
        } else if decide::is_reached(used.steps, self.steps) {
            Some(steps(self.steps))
        } else {
            None
        }
    }

    /// What was used of each limit, as `$1.20 of $5.00, 12m of 30m`.
    #[must_use]
    pub fn of_used(self, used: Self) -> String {
        let all = [
            (self.money, used.money, dollars as fn(u64) -> String),
            (self.seconds, used.seconds, duration),
            (self.steps, used.steps, steps),
        ];
        let limited = all.into_iter().filter(|(limit, ..)| *limit > 0);
        let parts = limited.map(|(limit, used, say)| format!("{} of {}", say(used), say(limit)));
        parts.collect::<Vec<_>>().join(", ")
    }

    /// The limits in `words`: `$5`, `30m`, `1h30m`, `50 steps`, any of them
    /// together; none for `off`. `None` when a word is not understood.
    #[must_use]
    pub fn of_words(words: &str) -> Option<Self> {
        let mut limit = Self::default();
        let words = words.to_lowercase();
        if words == "off" || words == "none" {
            return Some(limit);
        }
        let mut words = words.split_whitespace().peekable();
        words.peek()?;
        while let Some(word) = words.next() {
            let place;
            let amount = if word.starts_with('$') {
                place = &mut limit.money;
                money(word)
            } else if let Ok(count) = word.parse() {
                place = &mut limit.steps;
                let next = words.next().unwrap_or_default();
                matches!(next, "steps" | "step" | "turns" | "turn").then_some(count)
            } else {
                place = &mut limit.seconds;
                seconds(word)
            };
            let amount = amount.filter(|a| *a > 0)?;
            if std::mem::replace(place, amount) > 0 {
                return None;
            }
        }
        Some(limit)
    }

    /// As it is kept on disk.
    #[must_use]
    pub fn value(self) -> Value {
        Value::object([
            ("money", self.money.into()),
            ("seconds", self.seconds.into()),
            ("steps", self.steps.into()),
        ])
    }

    /// What was kept on disk.
    #[must_use]
    pub fn from_value(v: &Value) -> Self {
        let number = |key| v.get(key).as_u64().unwrap_or_default();
        Self {
            money: number("money"),
            seconds: number("seconds"),
            steps: number("steps"),
        }
    }
}

/// `$1.25` in millionths; to the cent.
fn money(word: &str) -> Option<u64> {
    let word = word.strip_prefix('$')?;
    let (whole, cents) = word.split_once('.').unwrap_or((word, "00"));
    let is_number = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    if !is_number(whole) || !is_number(cents) || cents.len() > 2 {
        return None;
    }
    let tenfold = if cents.len() == 1 { 10 } else { 1 };
    let cents = cents.parse::<u64>().ok()? * tenfold;
    let all = whole.parse::<u64>().ok()?.checked_mul(100)?;
    all.checked_add(cents)?.checked_mul(10_000)
}

/// `1h30m`, `90m`, `45s` in seconds.
fn seconds(word: &str) -> Option<u64> {
    let mut all = 0_u64;
    let mut rest = word;
    while !rest.is_empty() {
        let at = rest.find(|c: char| !c.is_ascii_digit())?;
        let number: u64 = rest[..at].parse().ok()?;
        let unit = match rest.as_bytes()[at] {
            b'h' => 3600,
            b'm' => 60,
            b's' => 1,
            _ => return None,
        };
        all = all.checked_add(number.checked_mul(unit)?)?;
        rest = &rest[at + 1..];
    }
    Some(all)
}

/// Millionths of a dollar, to the cent. What was used is rounded up: it is
/// never shown as less than it is.
#[must_use]
pub fn dollars(millionths: u64) -> String {
    let cents = millionths.div_ceil(10_000);
    format!("${}.{:02}", cents / 100, cents % 100)
}

fn duration(seconds: u64) -> String {
    let (hours, minutes) = (seconds / 3600, seconds / 60 % 60);
    match (hours, minutes, seconds % 60) {
        (0, 0, s) => format!("{s}s"),
        (0, m, 0) => format!("{m}m"),
        (0, m, s) => format!("{m}m{s}s"),
        (h, 0, _) => format!("{h}h"),
        (h, m, _) => format!("{h}h{m}m"),
    }
}

fn steps(count: u64) -> String {
    let plural = if count == 1 { "" } else { "s" };
    format!("{count} step{plural}")
}

/// A price in dollars as millionths, rounded up.
#[must_use]
#[allow(
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "a price is no more than some thousand dollars, and what is less than 0 or no number becomes 0"
)]
pub fn millionths(usd: f64) -> u64 {
    // What is left of a sum of prices, such as 1e-12, is no millionth.
    (usd * 1e6 - 1e-6).ceil() as u64
}

#[cfg(test)]
mod tests {
    use super::*;

    const fn amounts(money: u64, seconds: u64, steps: u64) -> Amounts {
        Amounts {
            money,
            seconds,
            steps,
        }
    }

    #[test]
    fn a_limit_is_read_as_it_is_said() {
        for (words, want) in [
            ("$5", amounts(5_000_000, 0, 0)),
            ("$0.5", amounts(500_000, 0, 0)),
            ("$12.34 1h30m", amounts(12_340_000, 5400, 0)),
            ("50 steps 45s", amounts(0, 45, 50)),
            ("1 turn", amounts(0, 0, 1)),
            ("$1 2H 3 Steps", amounts(1_000_000, 7200, 3)),
            ("off", amounts(0, 0, 0)),
        ] {
            assert_eq!(Amounts::of_words(words), Some(want), "{words}");
        }
    }

    #[test]
    fn a_limit_that_is_not_understood_is_none() {
        let big = format!("${}", u64::MAX);
        let long = format!("{}h", u64::MAX);
        for words in [
            "", "5", "$", "$x", "$5.", "$1.234", "$-1", "$0", "0m", "5 apples", "30", "m", "5d",
            "30m 20m", "$1 $2", "off now", "1é", &big, &long,
        ] {
            assert_eq!(Amounts::of_words(words), None, "{words:?}");
        }
    }

    #[test]
    fn the_limit_reached_is_named() {
        let limit = amounts(5_000_000, 1800, 50);
        for (used, want) in [
            (amounts(4_999_999, 1799, 49), None),
            (amounts(5_000_000, 0, 0), Some("$5.00")),
            (amounts(0, 1800, 0), Some("30m")),
            (amounts(0, 0, 51), Some("50 steps")),
        ] {
            assert_eq!(limit.reached(used).as_deref(), want);
        }
        let all = amounts(u64::MAX, u64::MAX, u64::MAX);
        assert_eq!(Amounts::default().reached(all), None, "0 is no limit");
    }

    #[test]
    fn what_was_used_stands_beside_its_limit() {
        let limit = amounts(5_000_000, 5400, 0);
        let said = limit.of_used(amounts(1_190_001, 725, 7));
        assert_eq!(said, "$1.20 of $5.00, 12m5s of 1h30m");
        let limit = amounts(0, 7200, 1);
        assert_eq!(
            limit.of_used(amounts(0, 9, 0)),
            "9s of 2h, 0 steps of 1 step"
        );
        assert!(Amounts::default().is_none() && !limit.is_none());
    }

    #[test]
    fn it_is_the_same_after_a_restart() {
        let limit = amounts(1, 2, 3);
        assert_eq!(Amounts::from_value(&limit.value()), limit);
        assert_eq!(Amounts::from_value(&Value::Null), Amounts::default());
    }

    #[test]
    fn a_price_is_never_rounded_down() {
        for (usd, want) in [
            (0.0, 0),
            (0.000_000_1, 1),
            (0.03 + 0.02, 50_000),
            (1.5, 1_500_000),
            (-1.0, 0),
            (f64::NAN, 0),
        ] {
            assert_eq!(millionths(usd), want, "{usd}");
        }
    }
}
