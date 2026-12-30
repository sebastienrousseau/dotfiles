#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/Fleet.lean says which machines are contacted, when that is a
# success, and what `dot fleet policy set` leaves. Here the real commands run
# with an ssh and a chezmoi that only write down what they were asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

# ssh ... -- TARGET COMMAND, or ssh TARGET COMMAND as push calls it.
sandbox_stub ssh <<'EOF'
case " $* " in *" -- "*) while [ "$1" != -- ]; do shift; done; shift ;; esac
printf '%s\n' "$1" >>"$WORK/contacted"
while IFS= read -r bad; do [ "$bad" != "$1" ] || exit 9; done <"$WORK/fails"
exit 0
EOF
sandbox_stub chezmoi <<'EOF'
[ "$1" != archive ] || echo made-up
EOF

# fleet_row MACHINES CONTACTED SUCCESS: write the hosts file, run the command.
fleet_row() {
  local rest="$1|" entry name target went=no
  : >"$WORK/contacted"
  : >"$WORK/fails"
  : >"$WORK/fleet.toml"
  while [[ -n "$rest" ]]; do
    entry="${rest%%|*}" rest="${rest#*|}"
    name="${entry%%=*}" target="${entry#*=}"
    if [[ "$target" == *=fails ]]; then
      target="${target%=fails}"
      printf '%s\n' "$target" >>"$WORK/fails"
    fi
    printf '[hosts.%s]\nssh = "%s"\n' "$name" "$target" >>"$WORK/fleet.toml"
  done
  SANDBOX_ENV=(DOTFILES_FLEET_HOSTS="$WORK/fleet.toml")
  sandbox_dot fleet apply --jobs 1 --cmd true
  [[ "$RC" -ne 0 ]] || went=yes
  printf '%s\t%s\t%s\n' "$1" "$(paste -s -d '|' "$WORK/contacted")" "$went"
}
test_start "machines_are_contacted_as_in_the_model"
proof_replay fleet-apply fleet_row

push_row() {
  local sent=no
  local -a more=()
  [[ "$2" == no ]] || more=(--dry-run)
  : >"$WORK/contacted"
  : >"$WORK/fails"
  SANDBOX_ENV=()
  sandbox_dot fleet push "$1" ${more[@]+"${more[@]}"}
  [[ ! -s "$WORK/contacted" ]] || sent=yes
  printf '%s\t%s\t%s\n' "$1" "$2" "$sent"
}
test_start "one_machine_is_sent_to_as_in_the_model"
proof_replay fleet-push push_row

# policy_is FILE: the file in the model's words.
policy_is() {
  local mode
  if [[ ! -e "$1" ]]; then
    printf gone
  elif mode="$(jq -er 'select(.rbac.roles.made.up == 1 and .other == [1,2]) | .rbac.enforcement' "$1" 2>/dev/null)"; then
    printf 'says:%s' "$mode"
  else
    printf broken
  fi
}
# set_mode ROOM MODE: the real command; without room no file can grow.
set_mode() {
  SANDBOX_ENV=(AGENT_PROFILE_CONFIG="$WORK/policy.json")
  if [[ "$1" == yes ]]; then
    sandbox_dot fleet policy set "$2"
    return
  fi
  RC=0
  (
    trap '' XFSZ
    ulimit -f 0
    env -i HOME="$SANDBOX_HOME" PATH="$STUBS:$WORK/base" TMPDIR="$WORK" WORK="$WORK" \
      AGENT_PROFILE_CONFIG="$WORK/policy.json" "$BASH" "$REPO_ROOT/bin/dot" fleet policy set "$2" >/dev/null 2>&1
  ) || RC=$?
}
# Four ways of being no policy are one in the model: each must do the same.
policy_row() {
  local content result="" said
  local -a contents=('{"rbac":{"enforcement":"'"${2#says:}"'","roles":{"made":{"up":1}}},"other":[1,2]}')
  [[ "$2" != broken ]] || contents=("" '{"rbac": {' '[1]' null)
  for content in "${contents[@]}"; do
    rm -f "$WORK/policy.json"
    if [[ "$2" != gone ]]; then
      printf '%s' "$content" >"$WORK/policy.json"
      chmod 640 "$WORK/policy.json"
    fi
    set_mode "$1" "$3"
    said=no
    [[ "$RC" -ne 0 ]] || said=yes
    said+="$(printf '\t%s' "$(policy_is "$WORK/policy.json")")"
    [[ "$said" != no* || "$2" == gone || "$(cat "$WORK/policy.json")" == "$content" ]] || said+=" and changed"
    [[ "$2" == gone || "$(ls -l "$WORK/policy.json")" == -rw-r-----* ]] || said+=" with other permissions"
    [[ -z "$result" || "$result" == "$said" ]] || said="$result / $said"
    result="$said"
  done
  [[ -z "$(find "$WORK" -maxdepth 1 -name 'policy.json.*')" ]] || result+=" and a file beside it"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$result"
}
test_start "the_policy_is_set_as_in_the_model"
proof_replay fleet-policy policy_row

test_start "a_policy_file_that_is_a_link_stays_one"
rm -f "$WORK/policy.json"
printf '{"rbac":{"enforcement":"strict"}}' >"$WORK/kept-elsewhere.json"
ln -s kept-elsewhere.json "$WORK/policy.json"
set_mode yes advisory
assert_equals "0:kept-elsewhere.json" "$RC:$(readlink "$WORK/policy.json")" "the link is there"
assert_equals "advisory" "$(jq -r .rbac.enforcement "$WORK/kept-elsewhere.json")" "and what it leads to has changed"

print_summary
