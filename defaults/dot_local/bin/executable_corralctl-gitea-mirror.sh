#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Mirror GitHub to the NAS Gitea, exactly.
#
# `corralctl sync` brings a destination to parity with the *local clone*
# (every local branch and tag there, nothing else). Working clones are the
# wrong source for that: they lag origin, hold local-only branches, and lack
# remote-only ones. So this keeps a dedicated mirror tree whose refs/heads
# and refs/tags are a forced, pruned copy of GitHub's, and syncs that with
# `corralctl sync --exact --verify`: corralctl forces what differs (naming
# every overwritten ref as old...new), points each Gitea default branch at
# the mirror's, and fails any repository whose refs it did not see match.
#
# Each mirror clone records what corralctl reads: GitHub's visibility in
# .git/corral-state.json (no record means private, and a public Gitea copy
# is then refused) and GitHub's default branch as origin/HEAD.
#
# Layout matches corralctl's: <mirror>/<visibility>/<language>/<repo>.
#
# Settings travel too: description, website, topics, the issues and wiki
# switches and the archived flag. Gitea refuses any push to an archived
# repository, even an empty one, so sync lifts the flag first and settings
# puts it back.
#
# For another owner, set CORRAL_OWNER and a CORRAL_MIRROR_DIR of its own; an
# organisation must also be named in CORRAL_GITEA_OWNER, and exist on gitea.
#
# Usage: corralctl-gitea-mirror.sh refresh|sync|verify|settings
#   refresh  clone/fetch every GitHub repo of $OWNER into the mirror tree
#   sync     refresh, corralctl sync --exact --verify to gitea (retried),
#            then settings
#   verify   compare every branch and tag hash, mirror vs gitea
#   settings copy the settings above from GitHub to gitea, where they differ
set -euo pipefail

OWNER="${CORRAL_OWNER:-sebastienrousseau}"
GITEA_OWNER="${CORRAL_GITEA_OWNER:-$OWNER}"
MIRROR="${CORRAL_MIRROR_DIR:-$HOME/.local/share/corral-mirror}"
JOBS="${CORRAL_JOBS:-8}"
GITEA_JOBS="${CORRAL_GITEA_JOBS:-4}"
SOURCE_URL="${CORRAL_SOURCE_URL:-https://github.com}"
GITEA_GIT_BASE="${CORRAL_GITEA_GIT_BASE:-git@git.hub:}"
RETRY_SLEEP="${CORRAL_RETRY_SLEEP:-300}"
LIST="$MIRROR/.github-repos.tsv"
# Without an explicit owner corralctl uses the token's own account.
TARGET="gitea${CORRAL_GITEA_OWNER:+:$CORRAL_GITEA_OWNER}"
SELF="${BASH_SOURCE[0]}"
export OWNER GITEA_OWNER MIRROR SOURCE_URL GITEA_GIT_BASE LIST

# name<TAB>visibility<TAB>language<TAB>default-branch, one per GitHub repo.
list_github() {
  gh repo list "$OWNER" --limit 2000 --json name,visibility,primaryLanguage,defaultBranchRef \
    --jq '.[] | [.name, (.visibility|ascii_downcase),
                 ((.primaryLanguage.name // "other")|ascii_downcase|gsub(" "; "-")),
                 (.defaultBranchRef.name // "")] | @tsv'
}

repo_dir() { # name -> its mirror clone, if any
  local d
  for d in "$MIRROR"/*/*/"$1"; do [[ -d "$d/.git" ]] && printf '%s\n' "$d"; done
  return 0
}
gitea_url() { printf '%s%s/%s.git\n' "$GITEA_GIT_BASE" "$GITEA_OWNER" "$1"; }

mirror_one() {
  local name="$1" vis="$2" lang="$3" default="$4" dest old
  dest="$MIRROR/$vis/$lang/$name"
  # Visibility or primary language changed on GitHub: move, don't re-clone.
  for old in "$MIRROR"/*/*/"$name"; do
    [[ -d "$old" && "$old" != "$dest" ]] || continue
    mkdir -p "${dest%/*}" && mv "$old" "$dest" && echo "MOVE  $name -> $vis/$lang"
  done
  if [[ ! -d "$dest/.git" ]]; then
    git clone -q --no-checkout "$SOURCE_URL/$OWNER/$name.git" "$dest" ||
      {
        echo "FAIL  $name (clone)"
        return 0
      }
  fi
  git -C "$dest" fetch -q --force --prune --prune-tags --update-head-ok origin \
    '+refs/heads/*:refs/heads/*' '+refs/tags/*:refs/tags/*' ||
    {
      echo "FAIL  $name (fetch)"
      return 0
    }
  if record_one "$dest" "$vis" "$default"; then
    echo "OK    $name"
  else
    echo "FAIL  $name (record)"
  fi
}

# Write what corralctl sync reads from a clone: the forge's visibility in
# the state sidecar `corralctl clone` keeps (other fields are preserved),
# and the forge's default branch as origin/HEAD and HEAD, which fetch never
# moves: a HEAD left on a branch renamed away upstream dangles once the
# fetch prunes it.
# A directory squatting on the record's path is a failure, not a place to
# move the record into (BSD mv has no -T to say so).
record_one() { # dest visibility default-branch
  local state="$1/.git/corral-state.json"
  case "$2" in
    public | private)
      if [[ -s "$state" ]]; then
        jq --arg v "$2" '.visibility = $v' "$state" >"$state.tmp"
      else
        jq -n --arg v "$2" '{visibility: $v}' >"$state.tmp"
      fi && [[ ! -d "$state" ]] && mv -f "$state.tmp" "$state" || return 1
      ;;
  esac
  [[ -z "$3" ]] || {
    git -C "$1" symbolic-ref refs/remotes/origin/HEAD "refs/remotes/origin/$3" &&
      git -C "$1" symbolic-ref HEAD "refs/heads/$3"
  }
}

cmd_refresh() {
  local list
  mkdir -p "$MIRROR"
  list="$(list_github)"
  [[ -n "$list" ]] || {
    echo "ERROR: empty repository list from GitHub" >&2
    return 1
  }
  printf '%s\n' "$list" >"$LIST"
  tr '\t\n' '\0\0' <"$LIST" |
    xargs -0 -r -n4 -P "$JOBS" bash "$SELF" __mirror_one |
    grep -v '^OK ' || true
  prune_gone
  echo "refresh: $(wc -l <"$LIST") GitHub repositories"
}

# Drop mirror entries whose repository no longer exists on GitHub. This only
# touches the mirror cache; the gitea copy is left for a human to decide.
prune_gone() {
  local dir name
  for dir in "$MIRROR"/*/*/*/; do
    [[ -d "$dir.git" ]] || continue
    name="$(basename "$dir")"
    grep -qxF "$name" < <(cut -f1 "$LIST") && continue
    rm -rf -- "$dir" && echo "GONE  $name (not on GitHub; mirror entry removed, gitea copy kept)"
  done
}

mirror_refs() { git -C "$1" for-each-ref --format='%(objectname) %(refname)' refs/heads refs/tags | sort; }

# Gitea's refs for a repo. Fails, rather than answering "no refs", when the
# NAS cannot be read, so an unreachable copy is never counted as identical.
gitea_refs() {
  local raw
  raw="$(git ls-remote --refs --heads --tags "$(gitea_url "$1")" 2>/dev/null)" || return 1
  [[ -z "$raw" ]] || tr '\t' ' ' <<<"$raw" | sort
}

verify_one() {
  local name="$1" dir mine theirs
  dir="$(repo_dir "$name")"
  [[ -n "$dir" ]] || return 0
  mine="$(mirror_refs "$dir")"
  [[ -n "$mine" ]] || return 0 # empty on GitHub; corralctl skips it too
  theirs="$(gitea_refs "$name")" || theirs="(unreadable)"
  if [[ "$mine" == "$theirs" ]]; then echo "SAME  $name"; else echo "DIFF  $name"; fi
}

# The NAS sshd resets connections under load, so gitea-facing steps run with
# less parallelism than the GitHub refresh.
each_repo() { # fn
  cut -f1 "$LIST" | tr '\n' '\0' |
    xargs -0 -r -n1 -P "$GITEA_JOBS" bash "$SELF" "__$1"
}

# corralctl does the converging and exits non-zero on any repository it
# could not bring to verified parity; the hash comparison after it is an
# independent check of the same claim.
converge() {
  corralctl sync "$MIRROR" --to "$TARGET@$GITEA_URL" --exact --verify \
    --concurrency "$GITEA_JOBS" && cmd_verify
}

need_gitea() {
  : "${GITEA_URL:?GITEA_URL must be set (see ~/.config/corral-sync.env)}"
  : "${GITEA_TOKEN:?GITEA_TOKEN must be set (see ~/.config/corral-sync.env)}"
}

# The token goes through curl's config on stdin, so it never lands in argv;
# -q ignores ~/.curlrc.
gitea_api() { # method path [json]
  # macOS bash 3.2 calls an empty array unbound, hence `${body[@]+...}`.
  local body=()
  [[ $# -lt 3 ]] || body=(-H 'Content-Type: application/json' -d "$3")
  printf 'header = "Authorization: token %s"\n' "$GITEA_TOKEN" |
    curl -q -sS --fail --max-time 30 -K - -X "$1" ${body[@]+"${body[@]}"} \
      "$GITEA_URL/api/v1/$2"
}

# Both listings as one JSON array of {name, archived, description, website,
# has_issues, has_wiki, topics}, so the two can be compared field by field.
SETTINGS='map({name, archived, description: (.description // ""),
  website: (.website // .homepage // ""), has_issues, has_wiki,
  topics: ((.topics // []) | sort)})'

github_settings() {
  local path="user/repos?affiliation=owner&per_page=100"
  [[ "$(gh api "users/$OWNER" --jq .type)" != Organization ]] ||
    path="orgs/$OWNER/repos?type=all&per_page=100"
  gh api --paginate "$path" | jq -s --arg o "$OWNER" \
    "add // [] | map(select(.owner.login == \$o)) | $SETTINGS"
}

gitea_settings() {
  local page=1 out all=""
  while :; do
    out="$(gitea_api GET "users/$GITEA_OWNER/repos?limit=50&page=$page")" || return 1
    [[ "$(jq length <<<"$out")" -gt 0 ]] || break
    all+="$out"
    page=$((page + 1))
  done
  jq -s "add // [] | $SETTINGS" <<<"$all"
}

# One line per repository whose settings differ: name, topics, the rest.
settings_plan() {
  local want have
  want="$(github_settings)" || return 1
  have="$(gitea_settings)" || return 1
  # On stdin: several hundred repositories do not fit in an argument.
  printf '%s\n' "$want" "$have" | jq -rs '. as [$want, $have]
    | ($have | map({(.name): .}) | add // {}) as $h
    | $want[] | select($h[.name] != null and $h[.name] != .)
    | [.name, ({topics} | tojson), (del(.name, .topics) | tojson)] | join("\t")'
}

# Topics first: they cannot change once the repository is archived.
cmd_settings() {
  local plan name topics patch changed=0 failed=0
  need_gitea
  plan="$(settings_plan)" || {
    echo "ERROR: could not compare settings; none changed" >&2
    return 1
  }
  while IFS=$'\t' read -r name topics patch; do
    [[ -n "$name" ]] || continue
    if gitea_api PUT "repos/$GITEA_OWNER/$name/topics" "$topics" >/dev/null &&
      gitea_api PATCH "repos/$GITEA_OWNER/$name" "$patch" >/dev/null; then
      changed=$((changed + 1))
    else
      echo "FAIL  $name (settings)"
      failed=$((failed + 1))
    fi
  done <<<"$plan"
  echo "settings: $changed changed, $failed failed"
  [[ $failed -eq 0 ]]
}

# Lift the archived flag so a push is accepted. A repository that is not on
# GitHub is never pushed to, so its flag is left alone.
unarchive() {
  local have name
  have="$(gitea_settings)" || return 1
  while IFS= read -r name; do
    grep -qxF "$name" < <(cut -f1 "$LIST") || continue
    gitea_api PATCH "repos/$GITEA_OWNER/$name" '{"archived":false}' >/dev/null || return 1
  done < <(jq -r '.[] | select(.archived) | .name' <<<"$have")
}

# Settings run even when the branches fell short, to put the flags back.
cmd_sync() {
  local rc=0
  need_gitea
  cmd_refresh
  unarchive || {
    echo "ERROR: could not lift the archived flags on gitea" >&2
    rc=1
  }
  [[ $rc -ne 0 ]] || converge_with_retries || rc=1
  cmd_settings || rc=1
  return "$rc"
}

converge_with_retries() {
  local attempt
  # The NAS sshd intermittently resets every connection (2026-10-23 04:00:
  # 205/212 kex resets); converging is idempotent, so retry.
  for attempt in 1 2 3; do
    converge && return 0
    [[ $attempt -lt 3 ]] || return 1
    echo "NOTICE: attempt $attempt left gitea short of GitHub; retrying in ${RETRY_SLEEP}s."
    sleep "$RETRY_SLEEP"
  done
}

cmd_verify() {
  local out
  [[ -r "$LIST" ]] || {
    echo "ERROR: no repository list; run refresh first" >&2
    return 1
  }
  out="$(each_repo verify_one | sort)"
  grep '^DIFF' <<<"$out" || true
  echo "verify: $(grep -c '^SAME' <<<"$out" || true) identical, $(grep -c '^DIFF' <<<"$out" || true) different"
  ! grep -q '^DIFF' <<<"$out"
}

case "${1:-}" in
  refresh) cmd_refresh ;;
  sync) cmd_sync ;;
  verify) cmd_verify ;;
  settings) cmd_settings ;;
  # A parallel worker: xargs re-enters this file rather than calling exported
  # functions, which run with no source file, so no error or coverage trace
  # could name their lines. Options are reset to what a `bash -c` child had.
  __mirror_one | __verify_one)
    set +eu +o pipefail
    "${1#__}" "${@:2}"
    ;;
  *)
    echo "usage: $0 refresh|sync|verify|settings" >&2
    exit 2
    ;;
esac
