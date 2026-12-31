// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

//! The entry point: the process's own arguments, streams and environment go
//! to the library, and its answer is the exit status.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

use std::io::{self, IsTerminal as _};
use std::process::ExitCode;

fn main() -> ExitCode {
    let arguments: Vec<String> = std::env::args_os()
        .skip(1)
        .map(|a| a.to_string_lossy().into_owned())
        .collect();
    let (mut output, mut errors) = (io::stdout(), io::stderr());
    ExitCode::from(dot_ui::dispatch(
        &arguments,
        dot_ui::Session {
            environment: petitcarnets::Environment::current(),
            input: Box::new(io::stdin()),
            output_is_terminal: output.is_terminal(),
            errors_are_terminal: errors.is_terminal(),
            output: &mut output,
            errors: &mut errors,
        },
    ))
}
