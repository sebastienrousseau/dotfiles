#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
#
# plugins/doctor/libexec/diagnose.sh: the lazy-load exemption for fnm/nvm/sdkman
# in the "uncached slow-init tools" probe. An fnm whose init is referenced
# from the zsh config but that has no lazy-load stub and no cache file must
# be reported as uncached; the same tool behind a lazy-load stub must not.
#
# PATH is a private bin of shims plus a "sysbin" of symlinked coreutils, so
# nothing from the host leaks in; HOME and /proc//sys roots are mktemp.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

DOCTOR="$REPO_ROOT/plugins/doctor/libexec/diagnose.sh"
WORK="$(mktemp -d -t doctor-cov.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

SYSBIN="$WORK/sysbin"
mkdir -p "$SYSBIN"
for tool in awk sed grep tr find date stat wc head tail basename dirname \
  readlink cut sort uniq cat mkdir mktemp printf hostname whoami rm touch ls env \
  python3 timeout locale tput; do
  p="$(command -v "$tool" 2>/dev/null || true)"
  [[ -n "$p" ]] && ln -sf "$p" "$SYSBIN/$tool"
done
ln -sf "${BASH:-$(command -v bash)}" "$SYSBIN/bash"

H="$WORK/home"
BIN="$WORK/bin"
mkdir -p "$H/.config/zsh" "$H/.local/share" "$H/.cache" "$H/.local/state" "$BIN"
printf '#!/bin/sh\necho "fnm 1.0.0"\n' >"$BIN/fnm"
cat >"$BIN/uname" <<'EOF'
#!/bin/sh
case "${1:-}" in
  -sr) echo "Linux 6.1.0" ;;
  -m | -p) echo "x86_64" ;;
  *) echo "Linux" ;;
esac
EOF
chmod +x "$BIN/fnm" "$BIN/uname"
printf 'eval "$(fnm env --use-on-cd)"\n' >"$H/.config/zsh/node.zsh"

OUT=""
doctor_run() {
  OUT="$(cd "$H" && env PATH="$BIN:$SYSBIN" HOME="$H" \
    XDG_CONFIG_HOME="$H/.config" XDG_DATA_HOME="$H/.local/share" \
    XDG_CACHE_HOME="$H/.cache" XDG_STATE_HOME="$H/.local/state" \
    SHELL="$BIN/zsh" DOTFILES_ACCESSIBILITY=1 NO_COLOR=1 \
    DOT_DOCTOR_OS_RELEASE="$H/os-release" DOT_DOCTOR_PROC_ROOT="$H/proc" \
    DOT_DOCTOR_SYS_ROOT="$H/sys" \
    "${BASH:-bash}" "$DOCTOR" 2>&1 </dev/null)" || true
}

test_start "doctor_flags_fnm_init_without_lazy_stub"
doctor_run
line="$(printf '%s\n' "$OUT" | grep 'uncached slow-init tools' || true)"
assert_contains "fnm" "$line" "eager fnm init flagged as uncached"

test_start "doctor_exempts_lazy_loaded_fnm"
printf '_lazy_load_fnm() { :; }\n' >>"$H/.config/zsh/node.zsh"
doctor_run
line="$(printf '%s\n' "$OUT" | grep 'uncached slow-init tools' || true)"
assert_contains "none detected" "$line" "lazy-loaded fnm is exempt"

test_start "doctor_counts_only_atuin_s_filter_patterns"
mkdir -p "$H/.config/atuin"
{
  printf 'cwd_filter = [\n'
  for n in 1 2 3 4 5 6 7 8 9 10 11 12; do printf '  "/tmp/%s",\n' "$n"; done
  printf ']\nhistory_filter = [\n  "^secret",\n]\n'
} >"$H/.config/atuin/config.toml"
doctor_run
assert_not_contains "patterns (chezmoi-managed)" "$OUT" "one pattern is not the managed list, whatever other lists hold"

# A package manager that cannot read its database (a container, a chroot)
# answers with an error; under pipefail that ended the report.
printf 'ID=test\nPRETTY_NAME="Test Linux"\n' >"$H/os-release"
for tool in dpkg rpm pacman; do
  test_start "doctor_survives_${tool}_without_a_database"
  printf '#!/bin/sh\nexit 1\n' >"$BIN/$tool"
  chmod +x "${BIN:?}/$tool"
  doctor_run
  assert_contains "0 ($tool)" "$OUT" "it counts no package"
  assert_contains "uncached slow-init tools" "$OUT" "and the report goes on"
  rm -f "${BIN:?}/$tool"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" == 0 ]]
