// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The reader takes what Go's `encoding/json` takes.

use super::*;

fn accepts(text: &str) -> bool {
    let mut r = Reader::new(text.as_bytes());
    r.skip().is_some() && r.peek().is_none()
}

#[test]
fn a_value_that_is_json_is_stepped_over_whole() {
    for s in [
        "null",
        "true",
        "false",
        "0",
        "-1.5e+3",
        "[]",
        "{}",
        " [ 1 , [ ] , { } ] ",
        r#"{"a":{"b":[1,{"c":"\u00e9\n"}],"d":{}},"e":""}"#,
    ] {
        assert!(accepts(s), "{s}");
    }
    let mut r = Reader::new(br#" [1,"]"] , 2"#);
    assert_eq!(r.skip(), Some(br#"[1,"]"]"#.as_slice()));
}

#[test]
fn a_value_that_is_not_json_is_refused() {
    for s in [
        "",
        "nul",
        "[1,]",
        "[1 2]",
        "[,",
        "{a:1}",
        r#"{"a" 1}"#,
        r#"{"a":1,}"#,
        r#"{"a":}"#,
        "\"a",
        "\"\n\"",
        r#""\x""#,
        r#""\u12g4""#,
        r#""\u12"#,
        "01",
        "1.",
        "-",
        "1e",
        "[",
        "{",
        "[}",
        "{]",
        "]",
        "+1",
        "[1]]",
        r#"{"a":1]"#,
    ] {
        assert!(!accepts(s), "{s}");
    }
}

#[test]
fn nesting_is_refused_beyond_what_go_reads() {
    let nested = |n| "[".repeat(n) + &"]".repeat(n);
    assert!(accepts(&nested(10_000)));
    assert!(!accepts(&nested(10_001)));
}

#[test]
fn a_name_is_given_with_its_escapes_read() {
    let mut seen = Vec::new();
    let ok = Reader::document(br#"{"a\u0062":1,"c":[2]}"#, |r, name| {
        seen.push(name.to_owned());
        r.skip().map(|_| ())
    });
    assert!(ok);
    assert_eq!(seen, ["ab", "c"]);
}

#[test]
fn a_document_is_one_object_and_nothing_more() {
    let skip = |r: &mut Reader<'_>, _: &str| r.skip().map(|_| ());
    assert!(Reader::document(b" {} \r", skip));
    assert!(Reader::document(b"null", skip));
    for s in ["", "[]", "{} {}", "1", "{\"a\":1", "nil"] {
        assert!(!Reader::document(s.as_bytes(), skip), "{s}");
    }
}

#[test]
fn a_string_is_read_with_its_escapes() {
    let read = |s: &[u8]| Reader::new(s).string().map(Cow::into_owned);
    assert_eq!(
        read(br#""\u00e9\ud83d\ude00\b\f\/\r\t\n\\\"x""#).unwrap(),
        "é😀\u{8}\u{c}/\r\t\n\\\"x"
    );
    assert_eq!(
        read(br#""\ud83dx\ud83d\u0041\udc00""#).unwrap(),
        "\u{FFFD}x\u{FFFD}A\u{FFFD}"
    );
    assert_eq!(read(b"\"a\xe6\x97b\"").unwrap(), "a\u{FFFD}\u{FFFD}b");
    assert_eq!(read(b"null").unwrap(), "");
    assert_eq!(read(b"5"), None);
}

#[test]
fn a_number_of_another_type_is_refused() {
    let whole = |s: &str| {
        let mut n = 7;
        Reader::new(s.as_bytes()).integer_into(&mut n).map(|()| n)
    };
    assert_eq!((whole("-0"), whole("null")), (Some(0), Some(7)));
    assert_eq!(whole("9223372036854775807"), Some(i64::MAX));
    for s in ["9223372036854775808", "1.0", "1e3", "\"1\"", "x", ""] {
        assert_eq!(whole(s), None, "{s}");
    }
    let real = |s: &str| {
        let mut n = 7.0;
        let there = Reader::new(s.as_bytes()).float_into(&mut n);
        there.map(|there| (there, n.to_string()))
    };
    assert_eq!(real("-2.5e1"), Some((true, "-25".into())));
    assert_eq!(real("null"), Some((false, "7".into())));
    assert_eq!((real("1e999"), real("true")), (None, None));
}

#[test]
fn items_are_read_one_by_one() {
    let sum = |s: &str| {
        let mut sum = 0;
        let mut n = 0;
        Reader::new(s.as_bytes())
            .items(|r| r.integer_into(&mut n).map(|()| sum += n))
            .map(|()| sum)
    };
    assert_eq!(
        (sum("[1, 2,3]"), sum("[]"), sum("null")),
        (Some(6), Some(0), Some(0))
    );
    assert_eq!((sum("[1,]"), sum("{}"), sum("[1")), (None, None, None));
}

#[test]
fn a_string_that_is_null_leaves_what_was_there() {
    let mut to = "before".to_owned();
    assert_eq!(Reader::new(b"null").string_into(&mut to), Some(()));
    assert_eq!(to, "before");
    assert_eq!(Reader::new(b"\"now\"").string_into(&mut to), Some(()));
    assert_eq!(to, "now");
    assert_eq!(Reader::new(b"7").string_into(&mut to), None);
}
