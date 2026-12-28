#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tools/ci/check-llms-txt.py: a path that is gone, a command that does not run
# and a domain left out each fail, by name; this repository's llms.txt passes.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHECK="$REPO_ROOT/tools/ci/check-llms-txt.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/check-llms.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/lib/dot/data" "$WORK/docs"
: >"$WORK/docs/here.md"
cat >"$WORK/lib/dot/data/commands.txt" <<'EOF'
dom|box|list||boxes
obj|box lid|show||lids
cmd|box list|@box list|read|Boxes
cmd|box new||write|Not built yet
alias|boxes|shortcut|box list|
alias|crate|removed|box|0.1.0
ent|box|shake||
EOF

# llms TEXT: check an llms.txt that holds TEXT and the domain line.
llms() {
  printf '# Demo\n\n%s\n\n| `dot box` | boxes |\n' "$1" >"$WORK/llms.txt"
  rc=0
  out="$(python3 "$CHECK" --root "$WORK" 2>&1)" || rc=$?
}

test_start "llms_txt_may_name_what_is_there"
llms 'See [here](docs/here.md#part), [the site](https://example.com/x), `dot box list --json`, `dot box lid`, `dot boxes`, `dot box shake`, `dot help all` and `dot <domain>`.'
assert_equals "0:" "$rc:$out" "paths, commands, objects, shortcuts and entry words"

test_start "llms_txt_may_not_name_what_is_gone"
llms '[Gone](docs/gone.md)'
assert_equals "1:check-llms-txt: llms.txt links docs/gone.md, which is not there" "$rc:$out" "a path"
for command in crate "box new" "box lift"; do
  llms "\`dot $command\`"
  assert_equals "1:check-llms-txt: llms.txt names \`dot $command\`, which is no command" "$rc:$out" "dot $command"
done

test_start "llms_txt_lists_every_domain"
llms ''
printf 'dom|lamp|show||light\n' >>"$WORK/lib/dot/data/commands.txt"
llms ''
assert_equals "1:check-llms-txt: llms.txt lacks the line: | \`dot lamp\` | light |" "$rc:$out" "a new domain"

test_start "llms_txt_of_this_repository"
rc=0
out="$(python3 "$CHECK" 2>&1)" || rc=$?
assert_equals "0:" "$rc:$out" "llms.txt is current"

print_summary
