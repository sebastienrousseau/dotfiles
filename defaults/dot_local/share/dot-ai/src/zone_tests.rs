// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! Zones built by hand, so that the tests need no zone files, and compared
//! with the days on which the clocks really turn.

use super::*;
use crate::calendar::moment;

/// A file as `zic` writes it: `changes` are moments and the kind from then.
fn zone_file(kinds: &[(i32, u8)], changes: &[(i64, u8)], rule: &str) -> Vec<u8> {
    let counts = |changes: usize, kinds: usize, names: usize| {
        [0, 0, 0, changes, kinds, names]
            .map(|n| u32::try_from(n).unwrap().to_be_bytes())
            .concat()
    };
    let mut file = [b"TZif2".as_slice(), &[0; 15], &counts(0, 1, 1), &[0; 7]].concat();
    file.extend(
        [
            b"TZif2".as_slice(),
            &[0; 15],
            &counts(changes.len(), kinds.len(), 4),
        ]
        .concat(),
    );
    file.extend(changes.iter().flat_map(|(at, _)| at.to_be_bytes()));
    file.extend(changes.iter().map(|(_, kind)| *kind));
    file.extend(kinds.iter().flat_map(|(offset, summer)| {
        let [a, b, c, d] = offset.to_be_bytes();
        [a, b, c, d, *summer, 0]
    }));
    file.extend(b"ABC\0");
    file.extend(format!("\n{rule}\n").bytes());
    file
}

pub(crate) fn zone_of(rule: &str) -> Zone {
    Zone::from_file(&zone_file(&[(0, 0)], &[], rule)).unwrap()
}

fn at(text: &str) -> i64 {
    moment(text).unwrap()
}

#[test]
fn the_offset_changes_at_the_second_the_clocks_turn() {
    for (rule, moments) in [
        (
            "CET-1CEST,M3.5.0,M10.5.0/3",
            [
                ("2026-03-29T01:00:00Z", 1, 2),
                ("2026-10-25T01:00:00Z", 2, 1),
            ],
        ),
        (
            "EST5EDT",
            [
                ("2026-03-08T07:00:00Z", -5, -4),
                ("2026-11-01T06:00:00Z", -4, -5),
            ],
        ),
        (
            "AEST-10AEDT,M10.1.0,M4.1.0/3",
            [
                ("2026-04-04T16:00:00Z", 11, 10),
                ("2026-10-03T16:00:00Z", 10, 11),
            ],
        ),
        (
            "<+00>0<+01>,J60/0,300/0",
            [
                ("2024-03-01T00:00:00Z", 0, 1),
                ("2024-10-26T23:00:00Z", 1, 0),
            ],
        ),
    ] {
        let zone = zone_of(rule);
        for (turn, before, after) in moments {
            let turn = at(turn);
            assert_eq!(zone.offset(turn - 1), before * 3600, "{rule} {turn}");
            assert_eq!(zone.offset(turn), after * 3600, "{rule} {turn}");
        }
    }
}

#[test]
fn the_last_week_of_a_month_is_the_fourth_or_the_fifth() {
    let zone = zone_of("AAA0BBB,M2.5.0/0,M12.5.4/0");
    // February 2026 has four Sundays, the last on the 22nd; February 2032 five.
    assert_eq!(zone.offset(at("2026-02-21T23:59:59Z")), 0);
    assert_eq!(zone.offset(at("2026-02-22T00:00:00Z")), 3600);
    assert_eq!(zone.offset(at("2032-02-28T23:59:59Z")), 0);
    assert_eq!(zone.offset(at("2032-02-29T00:00:00Z")), 3600);
    assert_eq!(zone.offset(at("2026-12-30T22:59:59Z")), 3600);
    assert_eq!(zone.offset(at("2026-12-30T23:00:00Z")), 0);
}

#[test]
fn a_day_ago_is_the_same_time_of_day_across_a_change() {
    let zone = zone_of("CET-1CEST,M3.5.0,M10.5.0/3");
    // 25 hours before noon after the clocks went back, 23 after they went on.
    let autumn = at("2026-10-25T12:00:00+01:00");
    assert_eq!(zone.days_after(autumn, -1), at("2026-10-24T12:00:00+02:00"));
    let spring = at("2026-03-29T12:00:00+02:00");
    assert_eq!(zone.days_after(spring, -1), at("2026-03-28T12:00:00+01:00"));
    // 02:30 is not there on March 29, and twice on October 25: Go's choice.
    assert_eq!(
        zone.days_after(at("2026-03-28T02:30:00+01:00"), 1),
        at("2026-03-29T03:30:00+02:00")
    );
    assert_eq!(
        zone.days_after(at("2026-10-24T02:30:00+02:00"), 1),
        at("2026-10-25T02:30:00+01:00")
    );
}

#[test]
fn a_day_begins_at_local_midnight_on_both_sides_of_a_change() {
    let zone = zone_of("CET-1CEST,M3.5.0,M10.5.0/3");
    for (moment, day) in [
        ("2026-10-24T21:59:59Z", "2026-10-24"),
        ("2026-10-24T22:00:00Z", "2026-10-25"),
        ("2026-10-25T22:59:59Z", "2026-10-25"),
        ("2026-10-25T23:00:00Z", "2026-10-26"),
    ] {
        assert_eq!(zone.date(at(moment)), day, "{moment}");
    }
}

#[test]
fn the_changes_a_file_lists_come_before_its_rule() {
    let kinds = [(500, 0), (3600, 0), (7200, 1), (-60, 0)];
    let file = zone_file(&kinds, &[(1000, 2), (2000, 1), (3000, 3)], "XYZ-3");
    let zone = Zone::from_file(&file).unwrap();
    let offsets = [999, 1000, 1999, 2000, 3000].map(|s| zone.offset(s));
    assert_eq!(offsets, [500, 7200, 7200, 3600, 3 * 3600]);
    // Without a rule, the last change holds.
    let zone = Zone::from_file(&zone_file(&kinds, &[(1000, 2), (3000, 3)], "")).unwrap();
    assert_eq!((zone.offset(1 << 40), zone.offset(2999)), (-60, 7200));
}

#[test]
fn the_time_before_the_first_change_is_standard_time() {
    let first = |kinds: &[(i32, u8)], used: u8| {
        Zone::from_file(&zone_file(kinds, &[(1000, used), (2000, 0)], ""))
            .unwrap()
            .offset(0)
    };
    assert_eq!(first(&[(60, 0), (120, 1)], 1), 60);
    assert_eq!(first(&[(60, 1), (120, 0)], 0), 120);
    assert_eq!(first(&[(60, 1), (120, 1)], 1), 60);
    // The nearest one before the summer time that is used first.
    assert_eq!(first(&[(60, 0), (90, 0), (120, 1)], 2), 90);
}

#[test]
fn a_file_of_the_first_version_has_times_of_32_bits() {
    let mut file = [b"TZif".as_slice(), &[0; 16]].concat();
    file.extend([0_u32, 0, 0, 1, 2, 1].iter().flat_map(|n| n.to_be_bytes()));
    file.extend((-100_i32).to_be_bytes());
    file.extend([1, 0, 0, 0, 60, 0, 0, 0, 0, 0, 120, 0, 0, 0]);
    let zone = Zone::from_file(&file).unwrap();
    assert_eq!((zone.offset(-101), zone.offset(-100)), (60, 120));
}

#[test]
fn a_damaged_file_is_no_zone_and_no_panic() {
    let whole = zone_file(&[(3600, 0), (7200, 1)], &[(1000, 1)], "CET-1");
    let rule = "\nCET-1\n".len();
    for len in 0..whole.len() - rule {
        assert!(Zone::from_file(&whole[..len]).is_none(), "{len}");
    }
    for i in 0..whole.len() {
        for byte in [0, 1, 0x7f, 0xff] {
            let mut damaged = whole.clone();
            damaged[i] = byte;
            let _ = Zone::from_file(&damaged).map(|z| z.offset(5000));
        }
    }
    assert!(Zone::from_file(&zone_file(&[], &[], "")).is_none());
    assert!(Zone::from_file(&zone_file(&[(0, 0)], &[(0, 1)], "")).is_none());
}

#[test]
fn a_rule_that_is_not_one_is_left_out() {
    for rule in [
        "",
        "A",
        "CET",
        "CET-",
        "CET-200",
        "CET-1:60",
        "<CET-1",
        "CET-1C",
        "CET-1CEST2:",
        "CET-1CEST,",
        "CET-1CEST,M3.5.0",
        "CET-1CEST,M3.5.0,",
        "CET-1CEST,M13.5.0,M10.5.0",
        "CET-1CEST,M3,M10.5.0",
        "CET-1CEST,M3.6.0,M10.5.0",
        "CET-1CEST,M3.5,M10.5.0",
        "CET-1CEST,M3.5.7,M10.5.0",
        "CET-1CEST,J0,J5",
        "CET-1CEST,366,5",
        "CET-1CEST,M3.5.0/x,5",
        "CET-1CEST,M3.5.0,M10.5.0,",
    ] {
        assert_eq!(Rule::parse(rule), None, "{rule}");
    }
    assert_eq!(Rule::parse("ABC+1:30:10").unwrap().standard, -5410);
    assert_eq!(
        Rule::parse("ABC1DEF0:30,1,2")
            .unwrap()
            .summer
            .unwrap()
            .offset,
        -1800
    );
}

#[test]
fn tz_names_a_file_a_zone_or_utc() {
    let folder = std::env::temp_dir().join(format!("dot-ai-zone-{}", std::process::id()));
    fs::write(&folder, zone_file(&[(0, 0)], &[], "XYZ-3")).unwrap();
    let path = folder.to_str().unwrap();
    assert_eq!(Zone::local(Some(path)).offset(0), 3 * 3600);
    assert_eq!(Zone::local(Some(&format!(":{path}"))).offset(0), 3 * 3600);
    fs::remove_file(&folder).unwrap();
    for tz in [path, "", ":", "UTC", "No/Such", "../etc/localtime"] {
        assert_eq!(Zone::local(Some(tz)).offset(0), 0, "{tz}");
    }
    // The system's own zone: whatever it is, it is within a day of UTC.
    assert!(Zone::local(None).offset(0).abs() < DAY);
}

#[test]
fn a_zone_is_named_by_its_file_but_not_from_outside_the_folders() {
    let folder = crate::test_folder::Folder::new();
    let file = folder.write("zone", zone_file(&[(0, 0)], &[], "XXX-2"));
    let offset = |tz: &str| Zone::local(Some(tz)).offset(0);
    let path = file.to_str().unwrap();
    assert_eq!([offset(path), offset(&format!(":{path}"))], [7200, 7200]);
    assert_eq!(offset(&format!("../../..{path}")), 0);
}

#[test]
fn what_a_file_says_of_leap_seconds_is_passed_over() {
    let mut file = zone_file(&[(3600, 0)], &[], "XXX-2");
    // The first three counts of each block are 1 now.
    for count in [20, 24, 28, 71, 75, 79] {
        assert_eq!(file[count..count + 4], [0; 4]);
        file[count + 3] = 1;
    }
    let rule = file.len() - "\nXXX-2\n".len();
    file.splice(rule..rule, [0; 12 + 1 + 1]);
    file.splice(51..51, [0; 8 + 1 + 1]);
    assert_eq!(Zone::from_file(&file).unwrap().offset(0), 7200);
}

#[test]
fn a_rule_may_count_its_days_and_minutes() {
    assert_eq!(zone_of("AAA-5:30:15").offset(0), 5 * 3600 + 30 * 60 + 15);
    assert_eq!(zone_of("AAA-167").offset(0), 167 * 3600);
    // The 60th day is March 1, also in a year whose February has 29.
    for (rule, year) in [("J60/0", 2026), ("J59/0", 2026), ("J60/0", 2028)] {
        let zone = zone_of(&format!("AAA0BBB,{rule},300/0"));
        let day = if rule == "J60/0" { "03-01" } else { "02-28" };
        let turn = at(&format!("{year}-{day}T00:00:00Z"));
        assert_eq!([turn - 1, turn].map(|s| zone.offset(s)), [0, 3600], "{day}");
    }
    // A summer that ends as it begins is none.
    let zone = zone_of("AAA0BBB,10/0,10/1");
    assert_eq!(zone.offset(at("2026-06-01T00:00:00Z")), 0);
}
