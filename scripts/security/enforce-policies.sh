#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Security Policy Enforcement Script
# This script enforces security policies across the dotfiles repository

set -euo pipefail

# Script configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
readonly REPO_ROOT
readonly POLICIES_DIR="${REPO_ROOT}/.github/security-policies"
# The audit log is state, not source: it lives under XDG_STATE_HOME so a run
# never writes into the checkout (or into whatever tree REPO_ROOT resolves to).
readonly LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dot/security"
readonly LOG_FILE="${LOG_DIR}/security-audit.log"
mkdir -p "${LOG_DIR}"
# The report stays at the root of a checkout (gitignored there, and CI
# uploads it from there); a packaged install's root is read-only, so there
# it goes beside the audit log.
if [[ -w "${REPO_ROOT}" ]]; then
  readonly REPORT_FILE="${REPO_ROOT}/security-report.md"
else
  readonly REPORT_FILE="${LOG_DIR}/security-report.md"
fi

# shellcheck source=../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${SCRIPT_DIR}/../../lib/dot/ui.sh"
ui_init

# Logging function (also writes to log file)
log() {
  local level="$1"
  shift
  local message="$*"
  local timestamp
  timestamp=$(date -u '+%Y-%m-%d %H:%M:%S UTC')
  echo "[${timestamp}] [${level}] ${message}" | tee -a "${LOG_FILE}"
}

# Per-check outcomes, recorded by main() and rendered by generate_report().
# Parallel arrays rather than an associative array: this runs under bash 3.2 on
# stock macOS, where `declare -A` does not exist.
CHECK_NAMES=()
CHECK_RESULTS=()

record_check() {
  CHECK_NAMES+=("$1")
  CHECK_RESULTS+=("$2")
}

# Error handling
error_exit() {
  log "ERROR" "$1"
  exit 1
}

# Check if required tools are installed.
#
# Only the tools every check needs are fatal. gitleaks, shellcheck and opa each
# back exactly one check, and treating them as fatal meant a machine without
# opa ran NO checks at all — as a pre-commit hook, that is a gate that silently
# does nothing on most contributors' machines. A missing optional tool now skips
# its own check and nothing else.
#
# A skip is never counted as a pass: it is reported as SKIPPED in the output and
# in the report, and DOTFILES_POLICY_STRICT=1 turns any skip into a hard error
# so CI can demand the full set.
MISSING_OPTIONAL=()

have_tool() {
  command -v "$1" >/dev/null 2>&1
}

check_dependencies() {
  log "INFO" "Checking dependencies..."

  local missing_required=()
  local tool

  for tool in grep find git; do
    have_tool "$tool" || missing_required+=("$tool")
  done

  if [[ ${#missing_required[@]} -gt 0 ]]; then
    error_exit "Missing required tools: ${missing_required[*]}"
  fi

  for tool in gitleaks shellcheck opa; do
    have_tool "$tool" || MISSING_OPTIONAL+=("$tool")
  done

  if [[ ${#MISSING_OPTIONAL[@]} -gt 0 ]]; then
    if [[ "${DOTFILES_POLICY_STRICT:-0}" == "1" ]]; then
      error_exit "Missing tools (strict mode): ${MISSING_OPTIONAL[*]}"
    fi
    log "WARN" "Not installed, related checks will be SKIPPED: ${MISSING_OPTIONAL[*]}"
  fi

  log "INFO" "Dependency check complete"
}

# What the running check found. A check returns 1 when it found something and
# leaves the number here: an exit status has eight bits, so 256 returned as a
# status would read as none.
FOUND=0

# repo_files [pattern] — NUL-separated list of TRACKED files.
#
# Every check below used to walk the working tree with `find`, which pulls in
# whatever happens to be sitting there: coverage/ alone is 165 MB of xtrace
# output and produced 50 of the 52 gitleaks findings on a clean checkout, and
# it is gitignored at .gitignore:80 with zero tracked files. A policy gate
# about the repository should examine the repository, so this asks git.
#
# Falls back to find when run outside a work tree (a tarball, say), with the
# same exclusions spelled out rather than assumed. Either way the paths are
# relative to REPO_ROOT, and the pattern is a file name at any depth: a plain
# pathspec `id_rsa` would match only at the root, hence `**/`.
repo_files() {
  local pattern="${1:-}"
  if ! git -C "${REPO_ROOT}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    _found_files "${pattern:-*}"
  elif [[ -n "$pattern" ]]; then
    git -C "${REPO_ROOT}" ls-files -z -- ":(glob)**/$pattern"
  else
    git -C "${REPO_ROOT}" ls-files -z
  fi
}

# _found_files <name-pattern>: the same list from find.
_found_files() {
  local file
  while IFS= read -r -d '' file; do
    printf '%s\0' "${file#"${REPO_ROOT}/"}"
  done < <(find "${REPO_ROOT}" -name "$1" -type f \
    -not -path "*/.git/*" -not -path "*/coverage/*" -not -path "*/node_modules/*" -print0)
}

# _scan_gitleaks: 1 when it finds something; a missing gitleaks is a skip.
#
# gitleaks in GIT mode, not --no-git.
#
# --no-git scanned the working tree, which meant gitignored build output
# (coverage/, 165 MB) and, worse, it cannot honour .gitleaksignore: those
# entries are fingerprinted `<commit>:<file>:<rule>:<line>`, and with no
# commit to key on, every allowlisted false positive came back. That is how
# this reported "potential secrets" while `gitleaks detect` over all 2278
# commits reported none.
#
# Git mode is also ~18x faster here: 10s against 3m0s.
_scan_gitleaks() {
  local gl_out line
  if ! have_tool gitleaks; then
    log "WARN" "⏭  gitleaks SKIPPED (not installed) — pattern scan still runs"
  elif gl_out="$(gitleaks detect --source="${REPO_ROOT}" \
    --config="${REPO_ROOT}/config/gitleaks.toml" \
    --redact --verbose --no-banner --no-color 2>&1)"; then
    log "INFO" "✅ No secrets detected by gitleaks"
  else
    log "WARN" "❌ Potential secrets detected by gitleaks"
    # Where, never what: --redact hides the value.
    while IFS= read -r line; do log "WARN" "   $line"; done < <(
      grep -E '^(File|Line|RuleID|Commit|Fingerprint):|ERR|FTL' <<<"$gl_out" | head -40
    )
    return 1
  fi
}

# A short list of patterns that are unambiguous on sight, scanned over
# TRACKED files only.
#
# The previous list could not pass on any real repository. `[0-9a-f]{32,}`
# matches every git SHA, checksum and fingerprint in the tree, so it fired
# unconditionally; and `key\s*=\s*"..."` matches documentation, test
# fixtures and any config key whose name ends in "key". Four of the six
# patterns reported a violation on a clean checkout, which trains a reader
# to ignore the output — the opposite of what a gate is for.
#
# What survives is the shapes that do not occur by accident. Everything
# else is gitleaks' job, and it does it with entropy analysis and an
# allowlist rather than a bare grep.
SECRET_PATTERNS=(
  'AKIA[0-9A-Z]{16}'                   # AWS access key id
  'ASIA[0-9A-Z]{16}'                   # AWS temporary access key id
  '-----BEGIN [A-Z ]*PRIVATE KEY-----' # any PEM private key block
  'xox[baprs]-[0-9A-Za-z-]{10,}'       # Slack token
  'ghp_[0-9A-Za-z]{36}'                # GitHub personal access token
  'AIza[0-9A-Za-z_-]{35}'              # Google API key
)

# _has_unmarked_match <pattern> <file>: whether a file with a match has one on
# a line that does not carry the gitleaks:allow marker. A file that no longer
# gives its lines has: it is reported, not passed.
_has_unmarked_match() {
  LC_ALL=C grep -qvF 'gitleaks:allow' <<<"$(LC_ALL=C grep -E -e "$1" -- "$2")"
}

# _scan_files: the files to scan, NUL-separated: every tracked one but the
# gitleaks configuration (below).
_scan_files() {
  local f
  while IFS= read -r -d '' f; do
    case "$f" in config/gitleaks.toml | .gitleaks.toml) continue ;; esac
    [[ ! -f "${REPO_ROOT}/$f" ]] || printf '%s\0' "${REPO_ROOT}/$f"
  done < <(repo_files)
}

# _files_with_secret <pattern>: the tracked files that hold it, one per line.
#
# Two kinds of file contain these shapes on purpose, and both already
# declare it using gitleaks' own conventions rather than a list kept here:
#
#   * the gitleaks config itself — it allowlists a fake AWS key by value,
#     so a rule-definition file necessarily holds the shape its rules
#     match. (Deliberately not quoted here: writing the literal out made
#     THIS file match its own pattern, which is the same self-match the
#     original guarded against with --exclude=enforce-policies.sh);
#   * fixtures that test secret detection — the atuin history filter's test
#     carries `export AWS_SECRET_ACCESS_KEY=ASIA...  # gitleaks:allow`,
#     because the point of the test is that such a line gets filtered.
#
# Honouring `gitleaks:allow` means one convention, already understood by
# contributors and by gitleaks, instead of a second exclusion list here
# that would drift out of step with the first.
#
# One grep reads 500 files at a time. One for each file and pattern was
# 19,000 processes here, and on macOS it twice reported a file that held
# nothing. A file grep cannot read is an error, not a pass.
_files_with_secret() {
  local pattern="$1" i rc list f
  shift
  for ((i = 1; i <= $#; i += 500)); do
    rc=0
    list="$(LC_ALL=C grep -lE -e "$pattern" -- "${@:i:500}")" || rc=$?
    [[ $rc -le 1 ]] || return "$rc"
    while IFS= read -r f; do
      [[ -z "$f" ]] || ! _has_unmarked_match "$pattern" "$f" || printf '%s\n' "${f#"${REPO_ROOT}/"}"
    done <<<"$list"
  done
}

# _none_found <message>: log it and succeed when nothing was found, else fail.
_none_found() {
  [[ $FOUND -eq 0 ]] || return 1
  log "INFO" "$1"
}

scan_secrets() {
  local pattern hits h f files=()
  log "INFO" "Scanning for hardcoded secrets..."

  FOUND=0
  _scan_gitleaks || FOUND=1
  while IFS= read -r -d '' f; do files+=("$f"); done < <(_scan_files)
  for pattern in "${SECRET_PATTERNS[@]}"; do
    hits="$(_files_with_secret "$pattern" ${files[@]+"${files[@]}"})" || {
      log "WARN" "❌ Cannot read every file, so the pattern scan is not complete"
      FOUND=$((FOUND + 1))
      break
    }
    [[ -n "$hits" ]] || continue
    log "WARN" "❌ Credential pattern ${pattern} found in:"
    head -10 <<<"$hits" | while IFS= read -r h; do
      log "WARN" "     ${h}"
    done
    FOUND=$((FOUND + 1))
  done

  _none_found "✅ No hardcoded secrets detected"
}

_check_world_writable_files() {
  local file perms abs
  while IFS= read -r -d '' file; do
    abs="${REPO_ROOT}/${file}"
    [[ -L "$abs" ]] && continue
    [[ -f "$abs" ]] || continue
    perms=$(stat -c %a "$abs" 2>/dev/null || stat -f %OLp "$abs" 2>/dev/null) || continue
    if ((8#${perms} & 8#0002)); then
      log "WARN" "❌ World-writable file: ${file} (${perms})"
      FOUND=$((FOUND + 1))
    fi
  done < <(repo_files)
}

_check_exec_text_files() {
  local ext file
  for ext in md txt json yaml yml toml; do
    while IFS= read -r -d '' file; do
      [[ -L "${REPO_ROOT}/${file}" ]] && continue
      if [[ -x "${REPO_ROOT}/${file}" ]]; then
        log "WARN" "❌ Executable text file: ${file}"
        FOUND=$((FOUND + 1))
      fi
    done < <(repo_files "*.${ext}")
  done
}

# Check file permissions
check_file_permissions() {
  log "INFO" "Checking file permissions..."
  FOUND=0
  _check_world_writable_files
  _check_exec_text_files
  _none_found "✅ File permissions are appropriate"
}

# Validate shell scripts
validate_shell_scripts() {
  log "INFO" "Validating shell scripts..."

  if ! have_tool shellcheck; then
    log "WARN" "⏭  Shell script validation SKIPPED (shellcheck not installed)"
    return 2
  fi

  FOUND=0
  # Tracked scripts only, at the severity CI gates on. Running plain
  # `shellcheck` here contradicted tools/ci and the Shell Lint workflow,
  # which use `-S error` / `-S warning`, so this reported "violations" for
  # style notes that the repository has deliberately decided not to gate.
  local script
  while IFS= read -r -d '' script; do
    [[ -f "${REPO_ROOT}/${script}" ]] || continue
    if ! shellcheck -S error -x "${REPO_ROOT}/${script}" >/dev/null 2>&1; then
      log "WARN" "❌ ShellCheck errors in: ${script}"
      FOUND=$((FOUND + 1))
    fi
  done < <(repo_files "*.sh")

  _none_found "✅ All shell scripts pass validation"
}

# check_environment_variables() was removed here.
#
# It warned when a file contained `^[A-Z_]+=...` but did not also contain
# `${VAR:-default}` ANYWHERE in the same file. That is not a security
# property: one defaulted variable anywhere exempted every assignment in the
# file, and a file with no defaults at all — a constants file, a .env
# template, a generated manifest — was flagged regardless of whether any
# value was sensitive. It ran `file` on every path in the working tree to
# decide what to read.
#
# There is no threshold that makes the condition meaningful, so it is gone
# rather than tuned. Hardcoded credentials are what gitleaks and the pattern
# list in scan_secrets() are for, and they judge the value rather than
# whether a neighbouring line happens to use parameter expansion.

# Validate OPA policies
validate_policies() {
  log "INFO" "Validating OPA policies..."
  FOUND=1

  if [[ ! -f "${POLICIES_DIR}/security.rego" ]]; then
    log "WARN" "❌ Security policy file not found"
    return 1
  fi

  if ! have_tool opa; then
    log "WARN" "⏭  OPA policy validation SKIPPED (opa not installed)"
    return 2
  fi

  if opa test "${POLICIES_DIR}" >/dev/null 2>&1; then
    log "INFO" "✅ OPA policies are valid"
    return 0
  else
    log "WARN" "❌ OPA policy validation failed"
    return 1
  fi
}

# Check for sensitive files
check_sensitive_files() {
  log "INFO" "Checking for sensitive files..."

  FOUND=0
  local sensitive_patterns=(
    "*.key"
    "*.pem"
    "*.p12"
    "*.pfx"
    "*.jks"
    "*.keystore"
    ".env"
    ".env.*"
    "credentials.json"
    "service-account.json"
    "id_rsa"
    "id_dsa"
    "id_ecdsa"
    "id_ed25519"
  )

  # Tracked files only. A `.env` a contributor keeps locally, or a key in an
  # ignored scratch directory, is not something this repository ships — and
  # flagging it trains people to ignore the check. What matters is whether
  # such a file is committed.
  #
  # Each name is meant at any depth: a committed `.ssh/id_rsa` is the
  # likeliest place for a private key to appear. repo_files sees to that.
  local pattern file
  for pattern in "${sensitive_patterns[@]}"; do
    while IFS= read -r -d '' file; do
      if [[ ! "$file" =~ (environment-template\.env|\.pub$|KEYS\.asc$) ]]; then
        log "WARN" "❌ Sensitive file committed: ${file}"
        FOUND=$((FOUND + 1))
      fi
    done < <(repo_files "${pattern}")
  done

  _none_found "✅ No sensitive files detected"
}

# Render the checklist from what actually ran, so a failing check cannot show
# a tick. The previous version printed six fixed ✅ lines regardless of outcome,
# including one for a check that no longer exists.
_report_checklist() {
  local i
  # An empty array expansion is an unbound-variable error under `set -u` on
  # bash 3.2, so the guard is load-bearing, not defensive noise.
  [[ ${#CHECK_NAMES[@]} -eq 0 ]] && return 0
  for i in "${!CHECK_NAMES[@]}"; do
    if [[ "${CHECK_RESULTS[$i]}" == "SKIPPED" ]]; then
      echo "- ⏭ ${CHECK_NAMES[$i]} — SKIPPED (required tool not installed)"
    elif [[ "${CHECK_RESULTS[$i]}" == "0" ]]; then
      echo "- ✅ ${CHECK_NAMES[$i]}"
    else
      echo "- ❌ ${CHECK_NAMES[$i]} (${CHECK_RESULTS[$i]} violation(s))"
    fi
  done
}

# Generate security report
generate_report() {
  local total_violations="$1"
  local report_file="${REPORT_FILE}"

  log "INFO" "Generating security report..."

  cat >"${report_file}" <<EOF
# Security Policy Enforcement Report

**Generated:** $(date -u '+%Y-%m-%d %H:%M:%S UTC')
**Repository:** $(basename "${REPO_ROOT}")
**Total Violations:** ${total_violations}

## Security Checks Performed

$(_report_checklist)

## Security Score

$(if [[ $total_violations -eq 0 ]]; then echo "🟢 **PASSED** - No security violations detected"; else echo "🔴 **FAILED** - ${total_violations} violations detected"; fi)

## Recommendations

1. Review any flagged violations in the audit log
2. Ensure proper file permissions (644 for files, 755 for executables)
3. Keep secrets out of tracked files; use the environment template for configuration
4. Run this script regularly as part of your development workflow

## Next Steps

- Fix any identified violations
- Run \`scripts/security/enforce-policies.sh\` again to verify fixes
- Consider setting up automated policy enforcement in CI/CD

---
*This report was generated by the automated security policy enforcement system.*
EOF

  log "INFO" "Security report generated: ${report_file}"
}

# _run_check <label> <tool> <function>: run it, record the outcome and add
# its violations to main's total. When the <tool> that backs the check is
# absent the check has said so itself: a skip adds nothing to the count and is
# rendered as SKIPPED, never as a tick; DOTFILES_POLICY_STRICT=1 makes it an
# error instead. An empty <tool> means the check always runs.
_run_check() {
  local count=0
  "$3" || count=$FOUND
  if [[ -n "$2" ]] && ! have_tool "$2"; then
    record_check "$1" "SKIPPED"
    return 0
  fi
  record_check "$1" "$count"
  total_violations=$((total_violations + count))
}

# _finish <violations>: print the verdict and end the script with it.
_finish() {
  if [[ $1 -eq 0 ]]; then
    ui_ok "All security checks passed"
    log "INFO" "Security policy enforcement completed successfully"
    exit 0
  fi
  ui_err "$1 violations" "Security policy enforcement failed"
  ui_warn "Details" "Check ${LOG_FILE}"
  ui_warn "Report" "Review ${REPORT_FILE}"
  log "ERROR" "Security policy enforcement failed with $1 violations"
  exit 1
}

# Main execution
main() {
  log "INFO" "Starting security policy enforcement..."

  # Initialize log file
  echo "# Security Audit Log - $(date -u '+%Y-%m-%d %H:%M:%S UTC')" >"${LOG_FILE}"

  check_dependencies

  # Report what is installed and stop, without scanning.
  #
  # A full pass walks every tracked file and runs shellcheck over each tracked
  # script — ~85s here. That is the right cost for a gate and the wrong cost
  # for a caller that only wants to know whether the tooling is present, or a
  # smoke test checking the command is wired up.
  #
  # The feature-matrix test got this for free from a bug: gitleaks and opa were
  # fatal dependencies, so on a machine without them the script exited before
  # doing any work. Fixing that turned a sub-second test into a full scan
  # inside a 120s budget, and it began failing on the macOS runners. This is
  # the same fast path, made deliberate and documented rather than accidental.
  if [[ "${DOTFILES_POLICY_DEPS_ONLY:-0}" == "1" ]]; then
    log "INFO" "Dependency check only (DOTFILES_POLICY_DEPS_ONLY=1); no scan performed"
    ui_ok "Dependencies checked"
    exit 0
  fi

  local total_violations=0
  local secrets_label="Secrets scanning (gitleaks + high-signal patterns)"
  have_tool gitleaks || secrets_label="Secrets scanning (pattern scan only, gitleaks absent)"

  _run_check "$secrets_label" "" scan_secrets
  _run_check "File permissions validation" "" check_file_permissions
  _run_check "Shell script analysis (shellcheck)" shellcheck validate_shell_scripts
  _run_check "OPA policy validation" opa validate_policies
  _run_check "Sensitive files detection" "" check_sensitive_files

  generate_report "$total_violations"
  _finish "$total_violations"
}

# Script entry point
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
