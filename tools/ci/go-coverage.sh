#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Which statements of a Go module do its tests run?
#
#   tools/ci/go-coverage.sh MODULE_DIR PROFILE [GO_TEST_ARG...]
#
# Runs the module's tests and writes PROFILE, in the format of go test
# -coverprofile. A statement counts whichever package's test ran it, and also
# when a command ran it that a test had built (core/internal/built).
set -euo pipefail

if (($# < 2)); then
  echo "Usage: tools/ci/go-coverage.sh MODULE_DIR PROFILE [GO_TEST_ARG...]" >&2
  exit 2
fi
module="$1"
case "$2" in
  /*) profile="$2" ;;
  *) profile="$PWD/$2" ;;
esac
shift 2
cd "$module"

DOT_GO_COVERAGE="$(mktemp -d "${TMPDIR:-/tmp}/go-coverage.XXXXXX")"
export DOT_GO_COVERAGE
trap 'rm -rf "${DOT_GO_COVERAGE:?}"' EXIT
go test -covermode=atomic -coverpkg=./... "$@" ./... -args -test.gocoverdir="$DOT_GO_COVERAGE"
go tool covdata textfmt -i="$DOT_GO_COVERAGE" -o="$profile"
