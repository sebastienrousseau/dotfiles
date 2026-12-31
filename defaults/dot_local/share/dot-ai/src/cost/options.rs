// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The words behind `dot ai cost show`.

pub(crate) const USAGE: &str = "usage: dot ai cost show [--by agent|host|day|model|session] \
[--session ID] [--runs] [--days N] [--json]";

/// What the rows of a report stand for.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum By {
    Agent,
    Host,
    Day,
    Model,
    Session,
}

impl By {
    const ALL: [Self; 5] = [
        Self::Agent,
        Self::Host,
        Self::Day,
        Self::Model,
        Self::Session,
    ];

    pub(crate) fn name(self) -> &'static str {
        match self {
            Self::Agent => "agent",
            Self::Host => "host",
            Self::Day => "day",
            Self::Model => "model",
            Self::Session => "session",
        }
    }

    fn named(name: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|by| by.name() == name)
    }
}

/// A report's options.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Options {
    pub by: By,
    /// One session, by its id or the beginning of it.
    pub session: String,
    /// `AGENT/SESSION`: print only today's cost and that session's.
    pub spend: String,
    pub days: i64,
    pub json: bool,
    pub tsv: bool,
    pub runs: bool,
}

impl Options {
    /// `None` when a word is not known, or a value is missing or wrong.
    pub(crate) fn parse(arguments: &[String]) -> Option<Self> {
        let mut out = Self {
            by: By::Agent,
            session: String::new(),
            spend: String::new(),
            days: 30,
            json: false,
            tsv: false,
            runs: false,
        };
        // An unknown word after --by is wrong only if no later one replaces it.
        let mut by = Some(By::Agent);
        let mut words = arguments.iter().map(String::as_str);
        while let Some(word) = words.next() {
            match word {
                "--json" => out.json = true,
                "--tsv" => out.tsv = true,
                "--runs" => out.runs = true,
                "--by" => by = By::named(words.next()?),
                "--session" => {
                    words.next()?.clone_into(&mut out.session);
                    by = Some(By::Model);
                }
                "--spend" => words.next()?.clone_into(&mut out.spend),
                "--days" | "--since" => {
                    out.days = words.next()?.parse().ok().filter(|n| *n >= 1)?;
                }
                _ => return None,
            }
        }
        out.by = by?;
        Some(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parsed(words: &str) -> Option<Options> {
        Options::parse(
            &words
                .split_whitespace()
                .map(str::to_owned)
                .collect::<Vec<_>>(),
        )
    }

    #[test]
    fn a_report_without_options_is_by_agent_over_thirty_days() {
        let o = parsed("").unwrap();
        assert_eq!(
            (o.by, o.days, o.json, o.tsv, o.runs),
            (By::Agent, 30, false, false, false)
        );
    }

    #[test]
    fn each_option_sets_its_own_value() {
        let o = parsed("--json --tsv --runs --spend a/b --since 7 --session x").unwrap();
        assert_eq!(
            (o.by, o.days, o.json, o.tsv, o.runs),
            (By::Model, 7, true, true, true)
        );
        assert_eq!((o.spend.as_str(), o.session.as_str()), ("a/b", "x"));
        assert_eq!(parsed("--session x --by day").unwrap().by, By::Day);
        assert_eq!(
            parsed("--by planet --by host --days +2").unwrap().by,
            By::Host
        );
        for by in By::ALL {
            assert_eq!(parsed(&format!("--by {}", by.name())).unwrap().by, by);
        }
    }

    #[test]
    fn a_wrong_option_is_refused() {
        for words in [
            "--by planet",
            "--days 0",
            "--days -1",
            "--days x",
            "--days 99999999999999999999",
            "--frob",
            "frob",
            "--session",
            "--by",
            "--spend",
            "--since",
            "--json=1",
        ] {
            assert_eq!(parsed(words), None, "{words}");
        }
    }
}
