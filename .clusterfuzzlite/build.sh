#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# ClusterFuzzLite build script — compiles the native Go fuzzers shared with the
# OSS-Fuzz integration. Add a harness by creating
# fuzz/<name>_test.go with `func Fuzz<Cap>(f *testing.F)`
# and appending a `build_fuzzer` line below.
set -euo pipefail

cd "$SRC/dotfiles/fuzz"

# Native Go fuzzers (func Fuzz*(f *testing.F) in *_test.go) are built with
# compile_native_go_fuzzer, which rewrites the stdlib testing import to the
# go-118-fuzz-build shim — ensure that shim is present in the module.
# IMPORTANT: each harness file must be SELF-CONTAINED.
# compile_native_go_fuzzer rewrites ONE *_test.go file into a regular .go
# file and builds it WITHOUT the package's other test files, so a harness
# that uses a symbol declared in a sibling _test.go builds under `go test`
# and then fails here with "undefined: <symbol>". Duplicate the symbol into
# the harness file, or put it in a non-test .go file in the package.
# tools/ci/check-fuzz-harness-self-contained.sh enforces this in CI.

# Harness inventory (keep in sync with docs/security/FUZZING.md):
#   FuzzValidateName / FuzzInitURLResolver - ports of the shell helpers
#   FuzzAI*  - ports of the dot-ai-tui parsers (defaults/dot_local/share/dot-ai-tui)
# dot-ai-tui is `package main` in its own module, which
# compile_native_go_fuzzer cannot import, so its parsers are ported into this
# package and are fuzzed in-module as well (its fuzz_test.go), where they run
# against the real implementation. dot-ui is Rust: its tests/any_input.rs.

go get github.com/AdamKorcz/go-118-fuzz-build/testing@v0.0.0-20250520111509-a70c2aa677fa

# build_fuzzer <go-function> <binary>: one harness of this package.
build_fuzzer() {
  compile_native_go_fuzzer github.com/sebastienrousseau/dotfiles/fuzz "$1" "$2"
}

build_fuzzer FuzzValidateName fuzz_validate_name
build_fuzzer FuzzFleetInputs fuzz_fleet_inputs
build_fuzzer FuzzSecretKey fuzz_secret_key
build_fuzzer FuzzGatewayGate fuzz_gateway_gate
build_fuzzer FuzzInitURLResolver fuzz_init_url_resolver
build_fuzzer FuzzAISessionFile fuzz_ai_session_file
build_fuzzer FuzzAISqliteOutput fuzz_ai_sqlite_output
build_fuzzer FuzzAIFenceTag fuzz_ai_fence_tag
build_fuzzer FuzzAIGatewayURL fuzz_ai_gateway_url

# Seed corpora: copy any *_seed_corpus/ dirs alongside the binaries.
for corpus in *_seed_corpus; do
  [[ -d "$corpus" ]] && cp -r "$corpus" "$OUT/" || true
done
