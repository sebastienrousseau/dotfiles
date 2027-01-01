#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# When the default registry does not answer, dot asks the repository it is
# made from for the same file; the signature still decides. A registry of the
# person's own has no second address. Offline: curl is a stand-in.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-second.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/home"
unset DOTFILES_REGISTRY_URL DOTFILES_REGISTRY_PUBKEY DOTFILES_REGISTRY_UNSIGNED XDG_CACHE_HOME XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME

# It notes each address; $DOWN is the host that does not answer.
cat >"$WORK/bin/curl" <<'CURL'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  case "$1" in -o) out="$2"; shift ;; https://*) url="$1" ;; esac
  shift
done
echo "$url" >>"$ASKED"
[[ "$url" != https://$DOWN/* ]] || exit 56
cp "$DOCS/registry${url##*/registry}" "$out" 2>/dev/null || exit 22
CURL
# Signed is what has this repository's signature file beside it.
cat >"$WORK/bin/minisign" <<'SIGN'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
  case "$1" in -x) sig="$2"; shift ;; esac
  shift
done
[[ "${FORGED:-0}" != 1 ]] && cmp -s "$sig" "$DOCS/registry.json.minisig"
SIGN
chmod +x "${WORK:?}/bin/curl" "${WORK:?}/bin/minisign"
export DOCS="$REPO_ROOT/docs" ASKED="$WORK/asked" NO_COLOR=1

GITHUB=https://raw.githubusercontent.com/sebastienrousseau/dotfiles/main/docs
OWN=https://doc.dotfiles.io

# list DOWN: the published modules, with that host down and nothing cached.
list() {
  rm -rf "${WORK:?}/home"
  mkdir "$WORK/home"
  : >"$ASKED"
  DOWN="$1" HOME="$WORK/home" PATH="$WORK/bin:$PATH" bash "$REPO_ROOT/bin/dot" cli list --available 2>&1
}

test_start "the_registry_answers"
assert_contains "ai-policy-pack" "$(list nobody)" "the modules are listed"
assert_equals "$OWN/registry.json $OWN/registry.json.minisig" "$(paste -sd' ' "$ASKED")" "and nobody else is asked"

test_start "the_registry_does_not_answer"
assert_contains "ai-policy-pack" "$(list doc.dotfiles.io)" "the modules are listed"
assert_equals "$OWN/registry.json $GITHUB/registry.json $OWN/registry.json.minisig $GITHUB/registry.json.minisig" \
  "$(paste -sd' ' "$ASKED")" "from the repository, with its signature"

test_start "the_signature_still_decides"
said="$(FORGED=1 list doc.dotfiles.io)"
assert_equals 1 "$((${?} != 0))" "a file without the right signature is refused"
assert_not_contains "ai-policy-pack" "$said" "and nothing of it is shown"

test_start "a_module_comes_from_there_too"
fetch='source "$1/lib/dot/sdk.sh"; source "$1/plugins/cli/libexec/registry/registry-url.sh"
  _registry_curl() { command curl -o "$2" "$1"; }; _registry_get "$2" "$3"'
module="$(cd "$DOCS/registry/modules" && printf '%s\n' *.tar.gz | sort | tail -1)"
DOWN=doc.dotfiles.io PATH="$WORK/bin:$PATH" bash -c "$fetch" _ "$REPO_ROOT" "$OWN/registry/modules/$module" "$WORK/module"
assert_equals "0|" "$?|$(cmp "$DOCS/registry/modules/$module" "$WORK/module" 2>&1)" "byte for byte"

test_start "another_registry_has_no_second_address"
for other in https://registry.example/registry.json https://doc.dotfiles.io/registryx.json https://doc.dotfiles.io.example/registry.json; do
  : >"$ASKED"
  DOWN="$(cut -d/ -f3 <<<"$other")" PATH="$WORK/bin:$PATH" bash -c "$fetch" _ "$REPO_ROOT" "$other" "$WORK/none"
  assert_equals "1|$other" "$?|$(paste -sd' ' "$ASKED")" "$other"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
