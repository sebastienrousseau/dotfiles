// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The local time zone, read from the system's own files (RFC 9636) as Go
//! reads them: the standard library knows no zones, and the C library is out
//! of reach without unsafe code.

use crate::calendar::{DAY, date_of, date_text, day_of, days_in, is_leap};
use std::fs;
use std::path::Path;

/// Where systems keep their zone files.
const FOLDERS: [&str; 4] = [
    "/usr/share/zoneinfo",
    "/usr/share/lib/zoneinfo",
    "/usr/lib/locale/TZ",
    "/etc/zoneinfo",
];

/// One offset of a zone, and from when until when it holds.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Span {
    offset: i64,
    start: i64,
    end: i64,
}

/// A time zone; the default is UTC.
#[derive(Debug, Clone, Default)]
pub struct Zone {
    /// The offset before the first change.
    first: i64,
    /// Each change: the moment, and the offset from then on.
    changes: Vec<(i64, i64)>,
    /// The rule for the time after the last change.
    rule: Option<Rule>,
}

impl Zone {
    /// The zone `TZ` names, or the system's when it is `None`; UTC when there
    /// is no such zone.
    #[must_use]
    pub fn local(tz: Option<&str>) -> Self {
        let read = |path: &Path| fs::read(path).ok().and_then(|b| Self::from_file(&b));
        let zone = match tz.map(|tz| tz.strip_prefix(':').unwrap_or(tz)) {
            None => read(Path::new("/etc/localtime")),
            Some("" | "UTC") => None,
            Some(tz) if tz.starts_with('/') => read(Path::new(tz)),
            Some(tz) if tz.split('/').any(|part| part == "..") => None,
            Some(tz) => FOLDERS.iter().find_map(|f| read(&Path::new(f).join(tz))),
        };
        zone.unwrap_or_default()
    }

    /// The zone a `TZif` file describes.
    #[must_use]
    pub fn from_file(bytes: &[u8]) -> Option<Self> {
        let mut file = Bytes(bytes);
        let old = Header::read(&mut file)?;
        if old.version == 0 {
            return Self::from_block(&mut file, &old, 4);
        }
        // The first block repeats the zone in 32 bits, for old readers.
        file.take(old.block_len(4)?)?;
        let header = Header::read(&mut file)?;
        let mut zone = Self::from_block(&mut file, &header, 8)?;
        let rule = file
            .0
            .strip_prefix(b"\n")
            .and_then(|r| r.strip_suffix(b"\n"));
        zone.rule = rule.and_then(|r| Rule::parse(std::str::from_utf8(r).ok()?));
        Some(zone)
    }

    fn from_block(file: &mut Bytes<'_>, h: &Header, width: usize) -> Option<Self> {
        let times = file.take(h.changes * width)?;
        let kinds_used = file.take(h.changes)?;
        let kinds: Vec<(i64, bool)> = file
            .take(h.kinds * 6)?
            .chunks_exact(6)
            .map(|k| (signed(&k[..4]), k[4] != 0))
            .collect();
        file.take(h.names + h.leaps * (width + 4) + h.standards + h.universals)?;
        let changes = times.chunks_exact(width).zip(kinds_used).map(|(at, kind)| {
            kinds
                .get(usize::from(*kind))
                .map(|(offset, _)| (signed(at), *offset))
        });
        Some(Self {
            first: first_offset(&kinds, kinds_used)?,
            changes: changes.collect::<Option<_>>()?,
            rule: None,
        })
    }

    fn span(&self, second: i64) -> Span {
        let at = self.changes.partition_point(|(from, _)| *from <= second);
        let end = self.changes.get(at).map_or(i64::MAX, |(from, _)| *from);
        let last = at.checked_sub(1).map(|i| self.changes[i]);
        let (start, offset) = last.unwrap_or((i64::MIN, self.first));
        let known = Span { offset, start, end };
        match &self.rule {
            Some(rule) if at == self.changes.len() => rule.span(second, start),
            _ => known,
        }
    }

    /// Seconds east of UTC at a moment.
    #[must_use]
    pub fn offset(&self, second: i64) -> i64 {
        self.span(second).offset
    }

    /// The local day of a moment.
    #[must_use]
    pub fn day(&self, second: i64) -> i64 {
        (second + self.offset(second)).div_euclid(DAY)
    }

    /// The local day of a moment, as `2006-01-02`.
    #[must_use]
    pub fn date(&self, second: i64) -> String {
        date_text(self.day(second))
    }

    /// The moment a local clock shows `local`, in seconds since a local 1970.
    /// Of a time that a change of the clocks leaves out or repeats, one side
    /// is taken: the one Go takes.
    #[must_use]
    pub fn moment(&self, local: i64) -> i64 {
        let guess = self.span(local);
        let second = local - guess.offset;
        if (guess.start..guess.end).contains(&second) || guess.offset == 0 {
            return second;
        }
        local - self.offset(second)
    }

    /// `days` days after a moment, at the same time of the local clock.
    #[must_use]
    pub fn days_after(&self, second: i64, days: i64) -> i64 {
        self.moment(second + self.offset(second) + days * DAY)
    }
}

/// The offset before the first change: the first kind when no change uses
/// it, else a kind of standard time, as in Go.
fn first_offset(kinds: &[(i64, bool)], used: &[u8]) -> Option<i64> {
    let first = kinds.first()?;
    if !used.contains(&0) {
        return Some(first.0);
    }
    let is_standard = |kind: &&(i64, bool)| !kind.1;
    let used_first = kinds.get(..usize::from(used[0]) + 1)?;
    let before = match used_first {
        [before @ .., (_, true)] => before.iter().rfind(is_standard),
        _ => None,
    };
    let standard = before.or_else(|| kinds.iter().find(is_standard));
    Some(standard.unwrap_or(first).0)
}

/// A big-endian number with a sign, of 4 or 8 bytes.
fn signed(bytes: &[u8]) -> i64 {
    let start = if bytes[0] >= 0x80 { -1 } else { 0 };
    bytes.iter().fold(start, |n, b| (n << 8) | i64::from(*b))
}

/// What is left of a file.
struct Bytes<'a>(&'a [u8]);

impl<'a> Bytes<'a> {
    fn take(&mut self, len: usize) -> Option<&'a [u8]> {
        let (taken, rest) = self.0.split_at_checked(len)?;
        self.0 = rest;
        Some(taken)
    }
}

/// How much of each thing a block holds.
struct Header {
    version: u8,
    universals: usize,
    standards: usize,
    leaps: usize,
    changes: usize,
    kinds: usize,
    names: usize,
}

impl Header {
    fn read(file: &mut Bytes<'_>) -> Option<Self> {
        file.0 = file.0.strip_prefix(b"TZif")?;
        let version = file.take(16)?[0];
        // No file is so large; and no sum of these can be too large to hold.
        let mut count = || {
            usize::try_from(signed(file.take(4)?))
                .ok()
                .filter(|n| *n < 1 << 24)
        };
        Some(Self {
            version,
            universals: count()?,
            standards: count()?,
            leaps: count()?,
            changes: count()?,
            kinds: count()?,
            names: count()?,
        })
    }

    /// The bytes of the block, with times of `width` bytes.
    fn block_len(&self, width: usize) -> Option<usize> {
        let counted = (self.changes * (width + 1)).checked_add(self.kinds * 6)?;
        let marks = self.leaps * (width + 4) + self.standards + self.universals;
        counted.checked_add(marks + self.names)
    }
}

/// The offsets after the last change a file lists, from a text such as
/// `CET-1CEST,M3.5.0,M10.5.0/3`.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Rule {
    standard: i64,
    summer: Option<Summer>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct Summer {
    offset: i64,
    from: Turn,
    to: Turn,
}

/// A day of the year and the second of its local time.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Turn {
    day: TurnDay,
    second: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TurnDay {
    /// From 1, with February 29 never counted.
    Fixed(i64),
    /// From 0, with February 29 counted.
    Counted(i64),
    /// A weekday (0 is Sunday) of a week of a month; week 5 is the last.
    Weekday { month: i64, week: i64, weekday: i64 },
}

impl Rule {
    fn parse(text: &str) -> Option<Self> {
        let mut r = RuleText(text);
        r.name()?;
        let standard = -r.offset()?;
        if r.is_at_end() {
            return Some(Self {
                standard,
                summer: None,
            });
        }
        let summer = Some(r.summer(standard)?);
        r.0.is_empty().then_some(Self { standard, summer })
    }

    fn span(&self, second: i64, since: i64) -> Span {
        let standard = Span {
            offset: self.standard,
            start: since,
            end: i64::MAX,
        };
        self.summer
            .as_ref()
            .map_or(standard, |summer| summer.span(second, self.standard))
    }
}

impl Summer {
    /// The span of a moment in a zone whose other offset is `standard`.
    fn span(&self, second: i64, standard: i64) -> Span {
        let (year, ..) = date_of(second.div_euclid(DAY));
        let [first, next] = [year, year + 1].map(|year| day_of(year, 1, 1) * DAY);
        let turns = self
            .turns(year, standard)
            .map(|(at, offset)| (first + at, offset));
        let [(start, inside), (end, outside)] = turns;
        if second < start {
            Span {
                offset: outside,
                start: first,
                end: start,
            }
        } else if second < end {
            Span {
                offset: inside,
                start,
                end,
            }
        } else {
            Span {
                offset: outside,
                start: end,
                end: next,
            }
        }
    }

    /// The two changes of a year, in order: the second of the year, and the
    /// offset from then on. In the south the year begins in summer.
    fn turns(&self, year: i64, standard: i64) -> [(i64, i64); 2] {
        let from = (self.from.second_of(year) - standard, self.offset);
        let to = (self.to.second_of(year) - self.offset, standard);
        if to.0 < from.0 {
            [to, from]
        } else {
            [from, to]
        }
    }
}

impl Turn {
    /// The local second of `year` at which the clocks turn.
    fn second_of(self, year: i64) -> i64 {
        let first = day_of(year, 1, 1);
        let day = match self.day {
            TurnDay::Fixed(day) => day - 1 + i64::from(is_leap(year) && day >= 60),
            TurnDay::Counted(day) => day,
            TurnDay::Weekday {
                month,
                week,
                weekday,
            } => {
                let month_starts = day_of(year, month, 1);
                // 1970 began on a Thursday.
                let ahead = (weekday - (month_starts + 4)).rem_euclid(7);
                let day = ahead + 7 * (week - 1);
                let back = if day >= days_in(month, year) { 7 } else { 0 };
                month_starts - first + day - back
            }
        };
        day * DAY + self.second
    }
}

/// What is left of a rule's text.
struct RuleText<'a>(&'a str);

impl RuleText<'_> {
    fn mark(&mut self, mark: char) -> Option<()> {
        self.0 = self.0.strip_prefix(mark)?;
        Some(())
    }

    /// Whether nothing more is said of the zone just read.
    fn is_at_end(&self) -> bool {
        self.0.is_empty() || self.0.starts_with(',')
    }

    /// The name of summer time, its offset (an hour more, if not given) and
    /// when it begins and ends (as in the United States, if not given).
    fn summer(&mut self, standard: i64) -> Option<Summer> {
        self.name()?;
        let offset = if self.is_at_end() {
            standard + 3600
        } else {
            -self.offset()?
        };
        if self.0.is_empty() {
            self.0 = ",M3.2.0,M11.1.0";
        }
        self.0 = self.0.strip_prefix([',', ';'])?;
        let from = self.turn()?;
        self.mark(',')?;
        let to = self.turn()?;
        Some(Summer { offset, from, to })
    }

    /// Steps over a zone's name: letters, or anything between `<` and `>`.
    fn name(&mut self) -> Option<()> {
        if let Some(quoted) = self.0.strip_prefix('<') {
            self.0 = quoted.split_once('>')?.1;
            return Some(());
        }
        let ends = |c: char| c.is_ascii_digit() || matches!(c, ',' | '-' | '+');
        let len = self.0.find(ends).unwrap_or(self.0.len());
        self.0 = &self.0[len..];
        (len >= 3).then_some(())
    }

    fn number(&mut self, min: i64, max: i64) -> Option<i64> {
        let len = self
            .0
            .find(|c: char| !c.is_ascii_digit())
            .unwrap_or(self.0.len());
        let (digits, rest) = self.0.split_at(len);
        self.0 = rest;
        digits.parse().ok().filter(|n| (min..=max).contains(n))
    }

    /// `[+-]hours[:minutes[:seconds]]`, in seconds.
    fn offset(&mut self) -> Option<i64> {
        let sign = if self.mark('-').is_some() { -1 } else { 1 };
        if sign == 1 {
            self.mark('+');
        }
        let mut seconds = self.number(0, 24 * 7)? * 3600;
        for unit in [60, 1] {
            if self.mark(':').is_none() {
                break;
            }
            seconds += self.number(0, 59)? * unit;
        }
        Some(sign * seconds)
    }

    fn turn(&mut self) -> Option<Turn> {
        let day = if self.mark('J').is_some() {
            TurnDay::Fixed(self.number(1, 365)?)
        } else if self.mark('M').is_some() {
            let month = self.number(1, 12)?;
            self.mark('.')?;
            let week = self.number(1, 5)?;
            self.mark('.')?;
            TurnDay::Weekday {
                month,
                week,
                weekday: self.number(0, 6)?,
            }
        } else {
            TurnDay::Counted(self.number(0, 365)?)
        };
        let second = if self.mark('/').is_some() {
            self.offset()?
        } else {
            2 * 3600
        };
        Some(Turn { day, second })
    }
}

#[cfg(test)]
#[path = "zone_tests.rs"]
pub(crate) mod tests;
