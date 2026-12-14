#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for tools/ci/mutation_sandbox.py.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

test_start "mutation_sandbox_prefix_and_fallback_paths"
python3 - "$REPO_ROOT/tools/ci/mutation_sandbox.py" <<'PY'
import importlib.util, io, os, sys
from contextlib import redirect_stderr
from unittest import mock

spec = importlib.util.spec_from_file_location("mutation_sandbox", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

# _works: success, non-zero exit, and OSError
with mock.patch.object(mod.subprocess, "run", return_value=mock.Mock(returncode=0)):
    assert mod._works(("true",)) is True
with mock.patch.object(mod.subprocess, "run", return_value=mock.Mock(returncode=1)):
    assert mod._works(("false",)) is False
with mock.patch.object(mod.subprocess, "run", side_effect=OSError("nope")):
    assert mod._works(("missing",)) is False

# prefix: unshare works
with mock.patch.object(mod.shutil, "which", return_value="/usr/bin/unshare"), \
     mock.patch.object(mod, "_works", return_value=True):
    assert mod.prefix() == list(mod.UNSHARE)

# prefix: unshare unavailable + explicit opt-out
buf = io.StringIO()
with mock.patch.object(mod.shutil, "which", return_value=None), \
     mock.patch.dict(os.environ, {"DOT_MUTATION_UNSANDBOXED": "1"}, clear=False), \
     redirect_stderr(buf):
    assert mod.prefix() == []
assert "without a PID namespace" in buf.getvalue()

# prefix: unshare unavailable + no opt-out -> exits
with mock.patch.object(mod.shutil, "which", return_value=None), \
     mock.patch.dict(os.environ, {"DOT_MUTATION_UNSANDBOXED": "0"}, clear=False):
    try:
        mod.prefix()
        raise AssertionError("expected SystemExit")
    except SystemExit as exc:
        assert "cannot start a PID namespace" in str(exc)
PY
assert_equals 0 $? "all mutation_sandbox.py branches pass"

test_summary
