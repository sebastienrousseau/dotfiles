// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau
//! FEATURES.md names only tests that exist, and at least one for each feature.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use std::collections::BTreeSet;
use std::path::Path;

/// The names of all test functions in the `.rs` files below `folder`.
fn test_names(folder: &Path, names: &mut BTreeSet<String>) {
    for entry in folder.read_dir().unwrap() {
        let path = entry.unwrap().path();
        if path.is_dir() {
            test_names(&path, names);
        }
        if path.extension().is_none_or(|kind| kind != "rs") {
            continue;
        }
        let source = std::fs::read_to_string(path).unwrap();
        for (_, after) in source
            .match_indices("#[test]")
            .map(|(at, mark)| source[at..].split_at(mark.len()))
        {
            let name = after.split_once("fn ").unwrap().1;
            names.insert(name.split('(').next().unwrap().to_owned());
        }
    }
}

#[test]
fn the_feature_list_names_tests_that_exist() {
    let mut tests = BTreeSet::new();
    let crate_folder = Path::new(env!("CARGO_MANIFEST_DIR"));
    test_names(&crate_folder.join("src"), &mut tests);
    test_names(&crate_folder.join("tests"), &mut tests);
    let features = include_str!("../FEATURES.md");
    let rows: Vec<&str> = features
        .lines()
        .filter(|line| {
            line.starts_with("| ") && !line.starts_with("| :") && *line != "| Feature | Tests |"
        })
        .collect();
    assert!(rows.len() > 20, "only {} features", rows.len());
    for row in rows {
        let cell = row.trim_end_matches(" |").rsplit(" | ").next().unwrap();
        let listed: Vec<&str> = cell.split('`').skip(1).step_by(2).collect();
        assert!(!listed.is_empty(), "no test: {row}");
        for name in listed {
            assert!(tests.contains(name), "no such test: {name}");
        }
    }
}
