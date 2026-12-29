// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Numbers, names and columns as the reports print them.

use crate::sanitise::one_line;
use petitcarnets::style::WidthMethod;

/// A count as a float, rounded once, to the nearest.
#[must_use]
pub fn float(n: i64) -> f64 {
    let high = i32::try_from(n >> 32).unwrap_or_default();
    let low = u32::try_from(n & 0xFFFF_FFFF).unwrap_or_default();
    f64::from(high) * 4_294_967_296.0 + f64::from(low)
}

/// `n` with a fixed number of decimals, as Go's `%.*f`.
#[must_use]
pub fn fixed(n: f64, decimals: usize) -> String {
    if n == f64::INFINITY {
        "+Inf".to_owned()
    } else {
        finite(n, decimals)
    }
}

fn finite(n: f64, decimals: usize) -> String {
    if n == f64::NEG_INFINITY {
        "-Inf".to_owned()
    } else {
        format!("{n:.decimals$}")
    }
}

/// An amount in US dollars.
#[must_use]
pub fn money(usd: f64) -> String {
    format!("${}", fixed(usd, 2))
}

/// A count, short: `950`, `1.5k`, `70k`, `1.5M`, `12.0B`.
#[must_use]
pub fn short_count(n: i64) -> String {
    match n {
        ..1000 => n.to_string(),
        1000..10_000 => {
            let k = fixed(float(n) / 1000.0, 1);
            format!("{}k", k.strip_suffix(".0").unwrap_or(&k))
        }
        10_000..1_000_000 => format!("{}k", n / 1000),
        1_000_000..1_000_000_000 => format!("{}M", fixed(float(n) / 1e6, 1)),
        _ => format!("{}B", fixed(float(n) / 1e9, 1)),
    }
}

/// How long ago something was, short: `5s`, `3m`, `2h`, `4d`.
#[must_use]
pub fn short_age(seconds: i64) -> String {
    match seconds {
        ..60 => format!("{seconds}s"),
        60..3600 => format!("{}m", seconds / 60),
        3600..86_400 => format!("{}h", seconds / 3600),
        _ => format!("{}d", seconds / 86_400),
    }
}

/// The days a report covers, in words.
#[must_use]
pub fn span_text(days: i64) -> String {
    if days == 1 {
        "last 1 day".to_owned()
    } else {
        format!("last {days} days")
    }
}

/// `text`, cleaned and on one line, cut or filled to `columns` cells.
#[must_use]
pub fn cell(text: &str, columns: usize) -> String {
    let text = one_line(text);
    let width = |s: &str| WidthMethod::GraphemeWidth.string_width(s);
    let mut out = if text.len() <= columns || width(&text) <= columns {
        text
    } else {
        let ends = text.char_indices().map(|(at, c)| at + c.len_utf8());
        let fits = ends.take_while(|end| width(&text[..*end]) < columns).last();
        format!("{}…", &text[..fits.unwrap_or(0)])
    };
    let room = columns.saturating_sub(width(&out));
    out.extend(std::iter::repeat_n(' ', room));
    out
}

/// The whole number `text` holds, as Go's `Atoi` gives it when its error is
/// not looked at: 0 for no number, the nearest limit for one too large.
#[must_use]
pub fn whole_number(text: &str) -> i64 {
    let digits = text.strip_prefix(['+', '-']).unwrap_or(text);
    if digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return 0;
    }
    let limit = if text.starts_with('-') {
        i64::MIN
    } else {
        i64::MAX
    };
    text.parse().unwrap_or(limit)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_count_becomes_the_nearest_float() {
        for (n, want) in [
            (0, "0"),
            (-1, "-1"),
            (i64::MAX, "9223372036854775807"),
            (i64::MIN, "-9223372036854775808"),
            (9_007_199_254_740_993, "9007199254740993"),
            (-9_007_199_254_740_995, "-9007199254740995"),
        ] {
            assert_eq!(float(n).to_bits(), want.parse::<f64>().unwrap().to_bits());
        }
    }

    #[test]
    fn a_count_is_shortened_to_what_can_be_read_at_a_glance() {
        for (n, want) in [
            (-5, "-5"),
            (999, "999"),
            (1000, "1k"),
            (1500, "1.5k"),
            (9999, "10k"),
            (999_999, "999k"),
            (1_000_000, "1.0M"),
            (999_999_999, "1000.0M"),
            (1_489_300_000, "1.5B"),
            (12_000_000_000, "12.0B"),
        ] {
            assert_eq!(short_count(n), want);
        }
    }

    #[test]
    fn an_age_is_given_in_its_largest_unit() {
        let ages = [-3, 59, 60, 3599, 3600, 86_399, 86_400, 900_000].map(short_age);
        assert_eq!(ages, ["-3s", "59s", "1m", "59m", "1h", "23h", "1d", "10d"]);
    }

    #[test]
    fn an_amount_that_is_no_number_is_named_as_go_names_it() {
        assert_eq!(money(1.005), "$1.00");
        assert_eq!(money(f64::INFINITY), "$+Inf");
        assert_eq!(
            (money(f64::NEG_INFINITY), money(f64::NAN)),
            ("$-Inf".into(), "$NaN".into())
        );
        assert_eq!(
            (span_text(1), span_text(30)),
            ("last 1 day".into(), "last 30 days".into())
        );
    }

    #[test]
    fn a_cell_has_the_width_asked_for() {
        assert_eq!(cell("ab", 4), "ab  ");
        assert_eq!(cell("abcdef", 4), "abc…");
        assert_eq!(cell("日本語", 4), "日… ");
        assert_eq!(cell("日本", 4), "日本");
        assert_eq!(cell("a\nb\x1b", 4), "a b\u{FFFD}");
        assert_eq!(cell("日本", 1), "…");
        assert_eq!(cell("👨‍👩‍👧ab", 3), "👨‍👩‍👧…");
    }

    #[test]
    fn a_text_that_is_no_number_counts_as_nothing() {
        for (text, want) in [
            ("42", 42),
            ("+7", 7),
            ("-3", -3),
            ("", 0),
            ("-", 0),
            ("1x", 0),
            ("1.5", 0),
            ("99999999999999999999", i64::MAX),
            ("-99999999999999999999", i64::MIN),
        ] {
            assert_eq!(whole_number(text), want, "{text}");
        }
    }
}
