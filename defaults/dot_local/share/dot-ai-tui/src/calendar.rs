// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Days, and times as agents write them (RFC 3339). A moment is a number of
//! seconds since 1970 in UTC; a day is a number of days since then.

/// Seconds in a day.
pub(crate) const DAY: i64 = 86_400;

/// The day of a date of the Gregorian calendar.
pub(crate) fn day_of(year: i64, month: i64, day: i64) -> i64 {
    let year = if month <= 2 { year - 1 } else { year };
    let era = year.div_euclid(400);
    let of_era = year.rem_euclid(400);
    let of_year = (153 * ((month + 9) % 12) + 2) / 5 + day - 1;
    era * 146_097 + of_era * 365 + of_era / 4 - of_era / 100 + of_year - 719_468
}

/// The year, month and day of the month of a day.
pub(crate) fn date_of(day: i64) -> (i64, i64, i64) {
    let day = day + 719_468;
    let era = day.div_euclid(146_097);
    let of_era = day.rem_euclid(146_097);
    let year = (of_era - of_era / 1460 + of_era / 36_524 - of_era / 146_096) / 365;
    let of_year = of_era - (365 * year + year / 4 - year / 100);
    let shifted = (5 * of_year + 2) / 153;
    let month = (shifted + 2) % 12 + 1;
    let of_month = of_year - (153 * shifted + 2) / 5 + 1;
    (year + era * 400 + i64::from(month <= 2), month, of_month)
}

pub(crate) fn is_leap(year: i64) -> bool {
    year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
}

pub(crate) fn days_in(month: i64, year: i64) -> i64 {
    match month {
        2 => 28 + i64::from(is_leap(year)),
        4 | 6 | 9 | 11 => 30,
        _ => 31,
    }
}

/// A day as `2006-01-02`.
#[must_use]
pub fn date_text(day: i64) -> String {
    let (year, month, day) = date_of(day);
    let sign = if year < 0 { "-" } else { "" };
    format!("{sign}{:04}-{month:02}-{day:02}", year.abs())
}

/// The time of day of `second`, as `15:04:05`.
#[must_use]
pub fn clock_text(second: i64) -> String {
    let s = second.rem_euclid(DAY);
    format!("{:02}:{:02}:{:02}", s / 3600, s / 60 % 60, s % 60)
}

/// A moment as RFC 3339, in a zone `offset` seconds east of UTC.
#[must_use]
pub fn rfc3339(second: i64, offset: i64) -> String {
    let local = second + offset;
    let (sign, minutes) = (if offset < 0 { '-' } else { '+' }, offset.abs() / 60);
    let zone = if offset == 0 {
        "Z".to_owned()
    } else {
        format!("{sign}{:02}:{:02}", minutes / 60, minutes % 60)
    };
    format!(
        "{}T{}{zone}",
        date_text(local.div_euclid(DAY)),
        clock_text(local)
    )
}

/// Reads fields of digits from the front of a text.
struct Fields<'a>(&'a [u8]);

impl Fields<'_> {
    fn mark(&mut self, mark: u8) -> Option<()> {
        self.0 = self.0.strip_prefix(&[mark])?;
        Some(())
    }

    /// A number of `len` digits, from `min` to `max`.
    fn number(&mut self, len: usize, min: i64, max: i64) -> Option<i64> {
        let (digits, rest) = self.0.split_at_checked(len)?;
        let n = digits.iter().try_fold(0, |n, b| {
            b.is_ascii_digit().then(|| n * 10 + i64::from(b - b'0'))
        })?;
        self.0 = rest;
        (min..=max).contains(&n).then_some(n)
    }

    /// The hour, which Go also takes with one digit.
    fn hour(&mut self) -> Option<i64> {
        let digits = self
            .0
            .iter()
            .take(2)
            .take_while(|b| b.is_ascii_digit())
            .count();
        self.number(digits.max(1), 0, 23)
    }

    /// A part of a second, which is left out.
    fn fraction(&mut self) {
        if let [b'.' | b',', digit, ..] = self.0 {
            if digit.is_ascii_digit() {
                let len = self.0[1..]
                    .iter()
                    .take_while(|b| b.is_ascii_digit())
                    .count();
                self.0 = &self.0[1 + len..];
            }
        }
    }

    /// Seconds east of UTC.
    fn offset(&mut self) -> Option<i64> {
        if self.mark(b'Z').is_some() {
            return Some(0);
        }
        let sign = if self.mark(b'-').is_some() {
            -1
        } else {
            self.mark(b'+').map(|()| 1)?
        };
        let hours = self.number(2, 0, 24)?;
        self.mark(b':')?;
        Some(sign * (hours * 3600 + self.number(2, 0, 60)? * 60))
    }
}

/// The moment an RFC 3339 text names. What Go's `time.Parse` takes is taken.
#[must_use]
pub fn moment(text: &str) -> Option<i64> {
    let mut f = Fields(text.as_bytes());
    let year = f.number(4, 0, 9999)?;
    f.mark(b'-')?;
    let month = f.number(2, 1, 12)?;
    f.mark(b'-')?;
    let day = f.number(2, 1, days_in(month, year))?;
    f.mark(b'T')?;
    let hour = f.hour()?;
    f.mark(b':')?;
    let minute = f.number(2, 0, 59)?;
    f.mark(b':')?;
    let second = f.number(2, 0, 59)?;
    f.fraction();
    let offset = f.offset()?;
    let of_day = hour * 3600 + minute * 60 + second;
    f.0.is_empty()
        .then(|| day_of(year, month, day) * DAY + of_day - offset)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_day_of_eight_centuries_has_its_date() {
        let (mut year, mut month, mut of_month) = (1600, 1, 1);
        for day in day_of(1600, 1, 1)..day_of(2400, 1, 1) {
            assert_eq!(date_of(day), (year, month, of_month));
            assert_eq!(day_of(year, month, of_month), day);
            of_month += 1;
            if of_month > days_in(month, year) {
                (month, of_month) = (month + 1, 1);
            }
            if month > 12 {
                (year, month) = (year + 1, 1);
            }
        }
        assert_eq!(day_of(1970, 1, 1), 0);
    }

    #[test]
    fn a_moment_is_written_as_it_is_read() {
        for s in [
            "2026-11-09T12:00:00Z",
            "2024-02-29T23:59:59-07:00",
            "1969-12-31T00:00:01+05:30",
            "0000-01-01T00:00:00Z",
        ] {
            let offset = Fields(&s.as_bytes()[19..]).offset().unwrap();
            assert_eq!(rfc3339(moment(s).unwrap(), offset), s);
        }
        assert_eq!(date_text(day_of(-12, 3, 4)), "-0012-03-04");
        assert_eq!(moment("2026-11-09T12:00:00Z"), Some(1_794_225_600));
    }

    #[test]
    fn a_time_is_read_as_go_reads_it() {
        let noon = moment("2026-11-09T12:00:00Z");
        for s in [
            "2026-11-09T12:00:00.123456789012Z",
            "2026-11-09T12:00:00,5Z",
            "2026-11-09T14:00:00+02:00",
            "2026-11-08T12:00:00-24:00",
            "2026-11-09T11:00:00-00:60",
        ] {
            assert_eq!(moment(s), noon, "{s}");
        }
        assert_eq!(
            moment("2026-11-09T8:00:00Z"),
            moment("2026-11-09T08:00:00Z")
        );
        for s in [
            "",
            "yesterday",
            "2026-11-09",
            "2026-11-09T12:00:00",
            "2026-13-09T12:00:00Z",
            "2026-02-29T12:00:00Z",
            "2026-11-09T24:00:00Z",
            "2026-11-09T12:60:00Z",
            "2026-11-09T12:00:60Z",
            "2026-11-09T12:00:00.Z",
            "2026-11-09T12:00:00+25:00",
            "2026-11-09T12:00:00Z ",
            "2026-11-09 12:00:00Z",
            "26-11-09T12:00:00Z",
            "2026-11-09T:00:00Z",
            "2026-11-09T12:00:00 02:00",
            "２026-11-09T12:00:00Z",
        ] {
            assert_eq!(moment(s), None, "{s}");
        }
    }
}
