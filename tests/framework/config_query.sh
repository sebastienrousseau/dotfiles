#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Read a workflow or another configuration file as the data it is, so that a
# test asserts on its structure, or runs one of its steps, whatever its
# spacing, order and comments.

_CONFIG_QUERY="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/config_query.py"

# config_query FILE EXPRESSION [ARGUMENT...]: print the value of a Python
# expression over the parsed file, `d`. See config_query.py.
config_query() { python3 "$_CONFIG_QUERY" "$@"; }

# workflow_run FILE JOB STEP: the script of the step of that name.
workflow_run() {
  config_query "$1" 'next(s["run"] for s in steps(args[0]) if s.get("name") == args[1])' "$2" "$3"
}
