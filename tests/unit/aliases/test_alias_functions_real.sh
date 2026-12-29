#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The functions in the alias files with the real programs behind them, in bash
# and in zsh: keys and certificates, expired gpg keys, permissions, archives and
# merged branches. In a home of their own, without a network.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

# gpg's agent wants a short path for its socket.
WORK="$(cd "$(mktemp -d /tmp/ar.XXXXXX)" && pwd -P)"
trap 'GNUPGHOME="$WORK/gpg" gpgconf --kill all 2>/dev/null; rm -rf "${WORK:?}"' EXIT
ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases"
SAFETY="$REPO_ROOT/defaults/dot_config/shell/05-core-safety.sh"

# run FILES CODE [NAME=VALUE...]: CODE after the alias files, in $SH and $DIR,
# with $INPUT typed. Sets OUT and RC.
INPUT=""
run() {
  local files="$1" code="$2"
  shift 2
  RC=0
  OUT="$(cd "$DIR" && printf '%s' "$INPUT" | env -i "${TRACE_ENV[@]}" HOME="$DIR" PATH="$PATH" TERM=dumb USER=tester \
    GIT_CONFIG_NOSYSTEM=1 GNUPGHOME="$WORK/gpg" OPENSSL_CONF="$WORK/openssl.cnf" "$@" \
    "$SH" -c 'code="$1"; shift; for f in "$@"; do . "$f"; done; eval "$code"' _ "$code" "$SAFETY" $files 2>&1)" || RC=$?
}
# mode FILE: its permission bits, on GNU or BSD stat.
mode() { stat -c '%a' "$1" 2>/dev/null || stat -f '%Lp' "$1"; }

printf '[req]\nprompt = no\ndistinguished_name = dn\nx509_extensions = ca\n[dn]\nCN = a.example\n[ca]\nbasicConstraints = CA:TRUE\n' >"$WORK/openssl.cnf"

certificates() {
  local ssl=""
  for f in certs connections conversion crypto csr keys server verification; do ssl+="$ALIASES/security/openssl-$f.aliases.sh "; done
  echo "a secret" >"$DIR/plain"

  test_start "${NAME}_keys_of_every_kind"
  run "$ssl" 'sslgenrsa rsa.pem && sslgenpkey ED25519 ed.pem && sslecparam prime256v1 ec.pem && sslrsapub rsa.pem rsa.pub'
  assert_equals "0 BEGIN PUBLIC KEY" "$RC $(head -n 1 "$DIR/rsa.pub" | tr -d -)" "are made: $OUT"
  run "$ssl" 'sslrsa rsa.pem; sslrsainfo rsa.pem; sslpkey ed.pem -noout -text; sslpkey ec.pem -noout -text'
  assert_contains "RSA key ok" "$OUT" "sslrsa checks one"
  assert_contains "2048 bit" "$OUT" "sslrsainfo shows its size, 2048 unless told"
  assert_contains "ED25519 Private-Key" "$OUT" "sslpkey any other"
  assert_contains "prime256v1" "$OUT" "and the curve"
  run "$ssl" 'sslgenrsa big.pem 3072 && sslrsainfo big.pem'
  assert_contains "3072 bit" "$OUT" "a size can be given"

  test_start "${NAME}_a_request_and_a_certificate"
  run "$ssl" 'sslreqnew key.pem csr.pem && sslreqinfo csr.pem && sslreqverify csr.pem'
  assert_equals 0 "$RC" "the request is made"
  assert_contains "a.example" "$OUT" "sslreqinfo shows the name"
  assert_contains "verify OK" "$OUT" "sslreqverify checks it"
  openssl req -new -x509 -nodes -config "$WORK/openssl.cnf" -keyout "$DIR/k.pem" -out "$DIR/c.pem" -days 30 2>/dev/null
  run "$ssl" 'sslx509info c.pem'
  assert_contains "Certificate:" "$OUT" "sslx509info"
  for f in "fp|Fingerprint=" "dates|notAfter=" "subject|a.example" "issuer|a.example" "check|SSL server"; do
    run "$ssl" "sslx509${f%%|*} c.pem"
    assert_contains "${f#*|}" "$OUT" "sslx509${f%%|*}"
  done
  run "$ssl" 'sslx509extract c.pem DER c.der && openssl x509 -inform DER -in c.der -noout -subject; sslverify -CAfile c.pem c.pem'
  assert_contains "a.example" "$OUT" "sslx509extract writes another format"
  assert_contains "c.pem: OK" "$OUT" "sslverify"

  test_start "${NAME}_containers_and_lists"
  INPUT=""
  run "$ssl" 'openssl() { case $1 in pkcs12) command openssl "$@" -passout pass:x -passin pass:x;; pkcs8) command openssl "$@" -passout pass:x;; *) command openssl "$@";; esac; }
    openssl pkcs12 -export -in c.pem -inkey k.pem -out own.p12; sslpkcs8 k.pem k8.pem'
  assert_contains "BEGIN ENCRYPTED PRIVATE KEY" "$(cat "$DIR/k8.pem")" "sslpkcs8 encrypts a key"
  run "$ssl" 'openssl() { command openssl "$@" -passout pass:x; }; sslpkcs12 c.pem k.pem all.p12
    openssl() { command openssl "$@" -passin pass:x; }; sslpkcs12extract all.p12 all.pem'
  assert_equals "2" "$(grep -c -- '-----BEGIN' "$DIR/all.pem")" "sslpkcs12 and back: certificate and key"
  : >"$DIR/index.txt"
  printf '[ca]\ndefault_ca = d\n[d]\ndatabase = index.txt\ndefault_md = sha256\ndefault_crl_days = 1\n' >"$DIR/ca.cnf"
  run "$ssl" 'sslca -config ca.cnf -gencrl -keyfile k.pem -cert c.pem -out crl.pem; sslcrl crl.pem'
  assert_contains "No Revoked Certificates." "$OUT" "sslcrl reads what sslca wrote"

  test_start "${NAME}_random_digest_and_encryption"
  run "$ssl" 'sslrand 8; sslrandhex 4; sslrandbase64 6; sslrandraw 5 | wc -c | tr -d " "'
  assert_equals "16 8 8 5" "$(awk '{ printf "%s%s", (NR > 1 ? " " : ""), (NR < 4 ? length($0) : $0) }' <<<"$OUT")" "as many as asked, in each form"
  run "$ssl" 'ssldigest sha256 plain'
  assert_contains "$(openssl dgst -sha256 -r "$DIR/plain" | cut -d' ' -f1)" "$OUT" "ssldigest"
  run "$ssl" 'sslenc aes-256-cbc plain a.enc -pbkdf2 -k pw && ssldec aes-256-cbc a.enc a.dec -pbkdf2 -k pw'
  assert_equals "a secret" "$(cat "$DIR/a.dec")" "sslenc and ssldec: $OUT"
  run "$ssl" 'openssl() { command openssl "$@" -k pw; }; sslaesenc plain b.enc && sslaesdec b.enc b.dec'
  assert_equals "a secret" "$(cat "$DIR/b.dec")" "sslaesenc and sslaesdec: $OUT"
  assert_not_contains "a secret" "$(tr -d '\0' <"$DIR/b.enc")" "and it was not in the clear between them"
}

# gpgclean looked at what a key can do in place of its validity: it kept every
# expired key, and deleted each one whose main key can encrypt.
expired_keys() {
  local gpg_file="$ALIASES/security/gpg-trust.aliases.sh"
  test_start "${NAME}_gpgclean_deletes_only_expired_keys"
  if ! command -v gpg >/dev/null 2>&1; then
    test_skip "gpg is not installed"
    return
  fi
  GNUPGHOME="$WORK/gpg" gpgconf --kill all 2>/dev/null
  rm -rf "${WORK:?}/gpg"
  mkdir -m 700 "$WORK/gpg"
  key() {
    GNUPGHOME="$WORK/gpg" gpg --batch --passphrase '' "${@:3}" --quick-gen-key "$1 <$1@example.com>" rsa2048 encr,sign "$2" >/dev/null 2>&1
  }
  key good never
  run "$gpg_file" gpgclean
  assert_equals "No expired keys found." "$OUT" "nothing to do"
  key old 1d --faked-system-time 20200101T000000
  # gpg keeps a public key while it has the secret one: theirs, not ours.
  GNUPGHOME="$WORK/gpg" gpg --batch --yes --delete-secret-keys \
    $(GNUPGHOME="$WORK/gpg" gpg --list-keys --with-colons 2>/dev/null | awk -F: '/^fpr/ { print $10 }') 2>/dev/null
  run "$gpg_file" gpgclean
  assert_contains "Found 1 expired key(s)" "$OUT" "it says how many"
  assert_equals "good <good@example.com>" \
    "$(GNUPGHOME="$WORK/gpg" gpg --list-keys --with-colons 2>/dev/null | awk -F: '/^uid/ { print $10 }')" "the valid one stays"
}

permissions() {
  local file="$ALIASES/chmod/chmod.aliases.sh" call name what from want
  # In zsh `path` is PATH: with a local of that name, no program was found.
  test_start "${NAME}_chmod_functions_change_the_mode"
  while read -r name from want; do
    : >"$DIR/f"
    chmod "$from" "$DIR/f"
    run "$file" "$name f"
    assert_equals "0 $want" "$RC $(mode "$DIR/f")" "$name: $from becomes $want"
  done <<'EOF'
chmod_u+x 644 744
chmod_u-x 744 644
chmod_u+w 444 644
chmod_u-w 644 444
chmod_u+r 244 644
chmod_u-r 644 244
chmod_g+x 644 654
chmod_g-x 654 644
chmod_g+w 644 664
chmod_g-w 664 644
chmod_g+r 604 644
chmod_g-r 644 604
chmod_o+x 644 645
chmod_o-x 645 644
chmod_o+w 644 646
chmod_o-w 646 644
chmod_o+r 640 644
chmod_o-r 644 640
chmod_a+x 644 755
chmod_a-x 755 644
chmod_a+w 444 666
chmod_a-w 666 444
chmod_a+r 200 644
chmod_a-r 644 200
EOF
  test_start "${NAME}_chmod_with_a_backup"
  for name in "chmod_b_644 f" "chmod_b_755 f" 'symbolic_permission u+x f "" true'; do
    rm -f "$DIR"/f*
    echo kept >"$DIR/f"
    run "$file" "$name"
    assert_equals "0 kept" "$RC $(cat "$DIR"/f.bak.*)" "$name keeps a copy"
  done
  rm -f "$DIR"/f*

  test_start "${NAME}_chmod_of_a_whole_folder_asks_first"
  mkdir -p "$DIR/tree/sub"
  : >"$DIR/tree/sub/f"
  while read -r name from want; do
    chmod "$from" "$DIR/tree/sub/f"
    INPUT=$'n\n'
    run "$file" "$name tree"
    assert_equals "1 $from" "$RC $(mode "$DIR/tree/sub/f")" "$name: no changes nothing"
    assert_contains "Operation cancelled." "$OUT" "which it says"
    INPUT=$'y\n'
    run "$file" "$name tree"
    assert_equals "0 $want" "$RC $(mode "$DIR/tree/sub/f")" "yes does: $want"
  done <<'EOF'
chmod_r_755 600 755
chmod_r_775 600 775
chmod_rb_755 600 755
chmod_ru+x 600 700
chmod_rg+x 600 610
chmod_ro+x 600 601
chmod_ra+x 600 711
EOF
  # 644 locks a folder: only its own mode can be read after that.
  for name in chmod_r_644 chmod_rb_644; do
    chmod -R 755 "$DIR/tree"
    rm -rf "${DIR:?}/tree/sub"
    run "$file" "$name tree"
    assert_equals 644 "$(mode "$DIR/tree")" "$name"
    chmod 755 "$DIR/tree"
    mkdir -p "$DIR/tree/sub"
  done
  INPUT=""

  test_start "${NAME}_chmod_refuses_what_it_cannot_do"
  run "$file" 'change_permission 9 tree'
  assert_equals "1|yes" "$RC|$([[ "$OUT" == *"Invalid permission format '9'"* ]] && echo yes)" "no such mode"
  for call in 'change_permission 644 gone' 'symbolic_permission u+x gone' 'show_permissions gone'; do
    run "$file" "$call"
    assert_equals "1|Error: Path does not exist: 'gone'." "$RC|$OUT" "$call"
  done

  test_start "${NAME}_permissions_says_what_a_path_is"
  : >"$DIR/f"
  chmod 400 "$DIR/f"
  mkfifo "$DIR/pipe"
  ln -s f "$DIR/link"
  python3 -I -c 'import os, socket, sys; os.chdir(sys.argv[1]); socket.socket(socket.AF_UNIX).bind("sock")' "$DIR"
  run "$file" 'show_permissions f'
  assert_contains "Read:    Yes" "$OUT" "readable"
  assert_contains "Execute: No" "$OUT" "not to run"
  while IFS='|' read -r name what; do
    run "$file" "show_permissions $name"
    assert_contains "Type: $what" "$OUT" "$name"
  done <<'EOF'
f|Regular file
tree|Directory
link|Symbolic link
pipe|Named pipe
sock|Socket
/dev/null|Character device
EOF
  run "$file" chmod_help
  assert_contains "chmod_rb_644" "$OUT" "and chmod_help lists the names"
}

archives() {
  local file="$ALIASES/archives/archives.aliases.sh" format ext
  test_start "${NAME}_an_archive_comes_back_as_it_was"
  mkdir -p "$DIR/data/in"
  echo one >"$DIR/data/a b"
  echo two >"$DIR/data/in/c"
  while read -r format ext; do
    run "$file" "compress $format data && extract data.$ext -d out-$format"
    assert_equals "0 one two" "$RC $(cat "$DIR/out-$format/data/a b" "$DIR/out-$format/data/in/c" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')" \
      "$format, into another folder: $(tail -n 1 <<<"$OUT")"
    run "$file" "list_archive data.$ext"
    assert_contains "data/in/c" "$OUT" "and list_archive shows what is in it"
  done < <(
    printf '%s\n' 'tar tar' 'tgz tar.gz'
    ! command -v bzip2 >/dev/null || echo 'tbz2 tar.bz2'
    ! command -v xz >/dev/null || echo 'txz tar.xz'
    ! command -v zstd >/dev/null || echo 'tzst tar.zst'
    ! command -v zip >/dev/null || ! command -v unzip >/dev/null || echo 'zip zip'
  )
  for format in gz bz2 xz zst; do
    case "$format" in gz) ext=gzip ;; bz2) ext=bzip2 ;; zst) ext=zstd ;; *) ext="$format" ;; esac
    command -v "$ext" >/dev/null || continue
    run "$file" "compress $format 'data/a b' one.$format && compress_large $format data/in/c && cp data/in/c.$format . && extract one.$format; extract c.$format"
    assert_equals "one two" "$(cat "$DIR/one" "$DIR/c" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')" "one file, $format"
    rm -f "$DIR"/one* "$DIR"/c*
  done

  test_start "${NAME}_a_file_in_another_folder_can_be_compressed"
  if command -v bzip2 >/dev/null; then
    run "$file" 'compress tbz2 data/in/c && list_archive data/in/c.tar.bz2'
    assert_equals "0" "$RC" "tbz2: $OUT"
    assert_contains "data/in/c" "$OUT" "with its place"
  fi

  test_start "${NAME}_a_backup_is_there_or_the_status_says_so"
  run "$file" 'backup data'
  assert_equals "0 1" "$RC $(find "$DIR" -maxdepth 1 -name 'data-backup-*.tar.gz' | grep -c .)" "backup makes one"
  assert_contains "Backup created: data-backup-" "$OUT" "it names it"
  assert_contains ".tar.gz" "$(tail -n 1 <<<"$OUT")" "in full"
  run "$file" 'tar() { return 2; }; backup data'
  assert_equals "1" "$RC" "a tar that fails fails it"
  echo broken >"$DIR/bad.tar.gz"
  run "$file" 'extract bad.tar.gz'
  assert_equals "1" "$RC" "and so does a broken archive for extract"
  for format in extract list_archive compress 'compress tar' compress_large backup; do
    run "$file" "$format"
    assert_equals "1 Usage: ${format%% *}" "$RC $(head -n 1 <<<"$OUT" | cut -d' ' -f1,2)" "$format without a file"
  done
  for format in extract list_archive backup 'compress_large gz'; do
    run "$file" "$format gone"
    assert_equals 1 "$RC" "$format of one that is not there"
  done
  : >"$DIR/x.what"
  : >"$DIR/x.what.gz"
  run "$file" 'compress_large gz x.what'
  assert_equals 1 "$RC" "nor is one that is there written over"
  assert_not_contains "Compressed" "$OUT" "and it does not say that it was"
  run "$file" 'list_archive x.what'
  assert_contains "unknown format" "$OUT" "a kind that nobody knows"
}

merged_branches() {
  local file="$ALIASES/git/git.aliases.sh"
  test_start "${NAME}_gcode_deletes_what_is_merged"
  mkdir "$DIR/repo"
  git -C "$DIR/repo" init -q -b main
  git -C "$DIR/repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty -m one
  git -C "$DIR/repo" branch done-1
  git -C "$DIR/repo" branch done-2
  git -C "$DIR/repo" checkout -q -b open
  git -C "$DIR/repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty -m two
  run "$file" 'cd repo && gcode'
  assert_equals "0 main open" "$RC $(git -C "$DIR/repo" branch --format='%(refname:short)' | tr '\n' ' ' | sed 's/ $//')" "and nothing else: $OUT"
  assert_not_contains "error:" "$OUT" "without an error for the branch it is on"
  assert_equals main "$(git -C "$DIR/repo" branch --show-current)" "it ends on the main one"
  git init -q --bare "$DIR/remote.git"
  run "$file" "cd repo && git checkout -q open && git remote add origin ../remote.git && gpb"
  assert_equals "0 origin/open" "$RC $(git -C "$DIR/repo" rev-parse --abbrev-ref 'open@{upstream}')" "gpb pushes the current one and follows it"
  run "$file" "cd repo && git checkout -q --detach && gpb"
  assert_equals "1" "$RC" "and says so when there is none: $OUT"
}

shells=("$BASH")
! zsh="$(type -P zsh)" || shells+=("$zsh")
for SH in "${shells[@]}"; do
  NAME="${SH##*/}"
  DIR="$WORK/$NAME"
  mkdir "$DIR"
  certificates
  expired_keys
  permissions
  archives
  merged_branches
done

print_summary
