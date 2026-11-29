# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Run each mutation test in its own PID namespace.

A mutant can turn a guarded `kill "$pid"` into `kill -1`, which signals
every process the user owns: on a workstation that ends the desktop
session, on a runner it kills the runner agent and the job hangs until
its timeout. Inside a PID namespace `kill -1` reaches only the test's
own processes.

The sandbox is required. Where it cannot start (no util-linux `unshare`,
or unprivileged user namespaces are disabled), the run stops rather than
mutate unprotected; DOT_MUTATION_UNSANDBOXED=1 overrides that, for a
throwaway machine only.
"""

from __future__ import annotations

import os
import shutil
import subprocess
import sys

UNSHARE = (
    "unshare",
    "--user",
    "--map-current-user",
    "--pid",
    "--fork",
    "--kill-child",
    "--mount-proc",
)


def _works(argv: tuple[str, ...]) -> bool:
    """True when `argv true` runs: the namespaces this kernel allows."""
    try:
        done = subprocess.run(
            [*argv, "true"], capture_output=True, timeout=10, check=False
        )
    except (OSError, subprocess.TimeoutExpired):
        return False
    return done.returncode == 0


def prefix() -> list[str]:
    """The argv prefix that sandboxes a test; exits when none is available."""
    if shutil.which("unshare") and _works(UNSHARE):
        return list(UNSHARE)
    if os.environ.get("DOT_MUTATION_UNSANDBOXED") == "1":
        print("warning: mutation tests run without a PID namespace", file=sys.stderr)
        return []
    sys.exit(
        "error: cannot start a PID namespace for the mutation tests "
        "(`unshare --user --pid` failed). A mutant can signal every process "
        "you own, so the run stops. On Ubuntu 24.04 allow unprivileged user "
        "namespaces (sysctl kernel.apparmor_restrict_unprivileged_userns=0), "
        "or set DOT_MUTATION_UNSANDBOXED=1 on a throwaway machine."
    )
