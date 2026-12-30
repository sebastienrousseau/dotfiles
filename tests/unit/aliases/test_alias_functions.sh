#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The functions in the alias files: which command each one runs, with which
# words, and that it runs none when a word is missing. In bash and in zsh, with
# a stand-in for every program that writes down how it was called.
#
# With the real openssl, gpg, chmod and tar: test_alias_functions_real.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/alias-functions.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases"
SAFETY="$REPO_ROOT/defaults/dot_config/shell/05-core-safety.sh"
STUBS="$WORK/stubs" BASE="$WORK/base"
mkdir -p "$STUBS" "$BASE" "$WORK/home/workspace" "$WORK/plain"
for tool in awk basename cat cut date dirname find grep head ls mkdir rm sed sort tail tee touch tr uname wc xargs; do
  ln -s "$(type -P "$tool")" "$BASE/$tool"
done

# A stand-in writes its name and words; one with a space in it goes in <>. What
# it prints comes from $SAYS/NAME, and its status from $SAYS/NAME.rc.
cat >"$WORK/stub" <<'EOF'
#!/bin/sh
line="${0##*/}"
for word in "$@"; do
  case "$word" in *" "* | "") line="$line <$word>" ;; *) line="$line $word" ;; esac
done
printf '%s\n' "$line" >>"$CALLS" # some echo makes a tab of \t
[ ! -f "$SAYS/${0##*/}" ] || cat "$SAYS/${0##*/}"
[ ! -f "$SAYS/${0##*/}.rc" ] || exit "$(cat "$SAYS/${0##*/}.rc")"
EOF
chmod +x "${WORK:?}/stub"
stubs() {
  local name
  for name in "$@"; do cp "$WORK/stub" "$STUBS/$name"; done
}
unstub() {
  local name
  for name in "$@"; do rm -f "${STUBS:?}/$name"; done
}
# says NAME TEXT [STATUS]: what the stand-in NAME prints and returns from now on.
says() {
  printf '%s' "$2" >"$WORK/says/$1"
  [[ -z "${3:-}" ]] || echo "$3" >"$WORK/says/$1.rc"
}
quiet() { rm -rf "${WORK:?}/says" && mkdir "$WORK/says"; }
quiet

# run FILE CODE [NAME=VALUE...]: CODE after the alias file, in $SH, with $INPUT
# typed. OUT: what it said; RC; CALLS: the programs it ran, joined with "; ".
INPUT="" OSTYPE_NOW=linux-gnu
run() {
  local file="$1" code="$2"
  shift 2
  : >"$WORK/calls"
  RC=0
  OUT="$(cd "$WORK/plain" && printf '%s' "$INPUT" | env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$STUBS:$BASE" TERM=dumb \
    CALLS="$WORK/calls" SAYS="$WORK/says" "$@" \
    "$SH" -c 'OSTYPE="$1"; . "$2"; . "$3"; eval "$4"' _ "$OSTYPE_NOW" "$SAFETY" "$ALIASES/$file.aliases.sh" "$code" 2>&1)" || RC=$?
  CALLS="$(awk '{ printf "%s%s", (NR > 1 ? "; " : ""), $0 }' "$WORK/calls")"
}

# FILE | CODE | the programs that it runs
RUNS='
security/ssh-keys | sshkeyed25519 me@host | ssh-keygen -t ed25519 -C me@host
security/ssh-keys | sshkeyrsa "my key" | ssh-keygen -t rsa -b 4096 -C <my key>
security/ssh-keys | sshfp "my key" | ssh-keygen -l -f <my key>
security/ssh-keys | sshfpsha256 k | ssh-keygen -l -E sha256 -f k
security/ssh-tunnels | sshtunl 8080 db 5432 me@host | ssh -L 8080:db:5432 me@host
security/ssh-tunnels | sshtunr 8080 db 5432 me@host | ssh -R 8080:db:5432 me@host
security/ssh-tunnels | sshtund me@host | ssh -D 8080 me@host
security/ssh-tunnels | sshtunnel 8000 80 me@host | ssh -N -L 8000:localhost:80 me@host
security/openssl-connections | sslconnect a.example | openssl s_client -connect a.example:443
security/openssl-connections | sslconnect a.example 8443 | openssl s_client -connect a.example:8443
security/openssl-connections | sslconnectsni a.example | openssl s_client -connect a.example:443 -servername a.example
security/openssl-connections | sslciphers a.example 443 HIGH | openssl s_client -connect a.example:443 -cipher HIGH
security/openssl-connections | sslshowcerts a.example | openssl s_client -connect a.example:443 -showcerts
security/openssl-connections | sslprotocol a.example 443 tls1_2 | openssl s_client -connect a.example:443 -tls1_2
security/openssl-server | sslserver c.pem k.pem | openssl version; openssl s_server -cert c.pem -key k.pem -accept 127.0.0.1:4433
security/openssl-server | sslserver c.pem k.pem 99 | openssl version; openssl s_server -cert c.pem -key k.pem -accept 127.0.0.1:99
security/openssl-server | sslca -config a.cnf | openssl ca -config a.cnf
security/openssl-verification | sslverifycapath c.pem | openssl verify -CApath /etc/ssl/certs/ c.pem
security/gpg-crypto | gpgencrypt me "a file" | gpg --encrypt --recipient me <a file>
security/gpg-crypto | gpgesign me f | gpg --encrypt --sign --recipient me f
security/gpg-keyserver | gpgkrecv ABC | gpg --keyserver hkps://keys.openpgp.org --recv-keys ABC
security/gpg-keyserver | gpgksend ABC | gpg --keyserver hkps://keys.openpgp.org --send-keys ABC
security/gpg-trust | gpgtrust ABC | gpg --edit-key ABC trust quit
security/nmap-scanning | nmscript vuln host | nmap --script vuln host
security/security-audit | f2bunban 192.0.2.1 | sudo fail2ban-client unban 192.0.2.1
security/ufw-rules | fwallow 22 | sudo ufw allow 22
security/ufw-rules | fwallowproto tcp a b | sudo ufw allow proto tcp from a to b
security/ufw-rules | fwdeny 22 | sudo ufw deny 22
security/ufw-rules | fwdenyproto tcp a b | sudo ufw deny proto tcp from a to b
security/ufw-rules | fwdelete "allow 22" | sudo ufw delete <allow 22>
security/ufw-rules | fwdeln 3 | sudo ufw delete 3
security/ufw-rules | fwlog low | sudo ufw logging low
security/crypto-utils | dot_hash_sha256 f | sha256sum f
security/crypto-utils | dot_hash_sha1 f | sha1sum f
security/crypto-utils | dot_hash_sha512 f | sha512sum f
security/crypto-utils | dot_hash_md5 f | md5sum f
docker/docker | denter web | docker swarm; docker exec -it web /bin/sh
docker/docker | denter web bash | docker swarm; docker exec -it web bash
docker/docker | dip web | docker swarm; docker inspect -f <{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}> web
docker/docker | dports | docker swarm; docker ps --format <table {{.Names}}\t{{.Ports}}>
docker/docker | dports web | docker swarm; docker port web
docker/docker | dpruneaf | docker swarm; docker system prune -af --volumes
clear/clear | cd_workspace; clear_screen | clear
clear/clear | clear_pwd_tree | clear; tree ./
clear/clear | clear_print_tree | clear; tree
legal/legal | fossology-start | docker run -d -p 127.0.0.1:8081:80 --name fossology fossology/fossology
legal/legal | scan_licenses_fn | trivy fs . --scanners license
legal/legal | check_cla_fn | gh pr checks --watch
python/python | python -V | python3 -V
python/python | pip list | pip3 list
python/python | python_speed "x = 1" | python3 -m timeit -s <x = 1>
python/python | python_profile a.py | python3 -m cProfile a.py
python/python | python_debug a.py | python3 -m pdb a.py
python/python | python_serve | python3 -m http.server --bind 127.0.0.1 8000
python/python | python_serve 9000 | python3 -m http.server --bind 127.0.0.1 9000
archives/archives | extract f.rar | unrar x f.rar
archives/archives | extract f.7z | 7z x f.7z
archives/archives | extract f.lzh | lha e f.lzh
archives/archives | extract f.arj | arj x f.arj
archives/archives | extract f.arc | arc e f.arc
archives/archives | extract f.dms | xdms u f.dms
archives/archives | extract f.Z | uncompress f.Z
archives/archives | extract f.lz4 | lz4 -d f.lz4
archives/archives | list_archive f.rar | unrar l f.rar
archives/archives | list_archive f.7z | 7z l f.7z
archives/archives | list_archive f.lzh | lha l f.lzh
archives/archives | list_archive f.arj | arj l f.arj
archives/archives | compress_large lz4 f.arj; rm f.arj.lz4 | lz4 -c f.arj
archives/archives | compress lz4 f.arj; rm f.arj.lz4 | lz4 -c -6 f.arj
git/git | grescl | git reset --hard HEAD~1; git clean -fd
git/git | gresh | git reset --hard HEAD~1
git/git | gresp | git reset --hard; git clean -ffd
git/git | undopush | git push -f origin HEAD^:main
diagnostics/diagnostics | cdot; echo | chezmoi source-path
'
# FILE | functions, each with one word too few
MISSING='
security/ssh-keys | sshkeyed25519, sshkeyrsa, sshfp, sshfpsha256
security/ssh-tunnels | sshtunl 1 2 3, sshtunr 1 2 3, sshtund, sshtunnel 1 2
security/openssl-certs | sslx509info, sslx509fp, sslx509dates, sslx509subject, sslx509issuer, sslx509check, sslx509extract a b
security/openssl-connections | sslconnect, sslconnectsni, sslciphers a b, sslshowcerts, sslprotocol a b
security/openssl-conversion | sslpkcs12 a b, sslpkcs12extract a, sslpkcs8 a
security/openssl-crypto | ssldigest sha256, sslrand, sslrandraw, sslrandhex, sslrandbase64, sslenc a b, ssldec a b, sslaesenc a, sslaesdec a
security/openssl-csr | sslreqnew a, sslreqinfo, sslreqverify
security/openssl-keys | sslgenrsa, sslgenpkey RSA, sslecparam a, sslrsa, sslrsainfo, sslrsapub a, sslpkey
security/openssl-server | sslserver a
security/openssl-verification | sslverify, sslverifycapath, sslcrl
security/gpg-crypto | gpgencrypt me, gpgesign me
security/gpg-keyserver | gpgkrecv, gpgksend
security/gpg-trust | gpgtrust
security/nmap-scanning | nmscript vuln
security/security-audit | f2bunban
docker/docker | denter, dip
security/ufw-rules | fwallow, fwallowproto tcp a, fwdeny, fwdenyproto tcp a, fwdelete, fwdeln, fwlog
python/python | python_speed, python_profile, python_debug, python_new_project
'
stubs openssl gpg ssh ssh-keygen nmap sudo ufw fail2ban-client docker clear tree trivy gh python3 pip3 \
  sha256sum sha1sum sha512sum md5sum unrar 7z lha arj arc xdms uncompress lz4 git chezmoi
for kind in rar 7z lzh arj arc dms Z lz4; do : >"$WORK/plain/f.$kind"; done

# check_shell: both tables, in $SH.
check_shell() {
  local file code want name call wrong=""
  while IFS='|' read -r file code want; do
    [[ -n "$file" ]] || continue
    file="${file% }" code="${code# }" code="${code% }" want="${want# }"
    run "$file" "$code" DOTFILES_ENABLE_DANGEROUS_ALIASES=1
    [[ "$RC|$CALLS" == "0|$want" ]] || wrong+="$code: ran '$CALLS', status $RC; $OUT"$'\n'
  done <<<"$RUNS"
  test_start "${NAME}_each_function_runs_its_command"
  assert_equals "" "$wrong" "with the words it was given"
  wrong=""
  while IFS='|' read -r file code; do
    [[ -n "$file" ]] || continue
    while IFS= read -r call; do
      name="${call%% *}"
      run "${file% }" "$call"
      [[ "$RC|${CALLS#docker swarm}|$OUT" == "1||Usage: $name"* ]] || wrong+="$call: ran '$CALLS', status $RC; $OUT"$'\n'
    done < <(tr ',' '\n' <<<"$code" | sed 's/^ *//')
  done <<<"$MISSING"
  test_start "${NAME}_a_missing_word_shows_the_usage"
  assert_equals "" "$wrong" "with status 1, and runs nothing"
}

docker_lists() {
  test_start "${NAME}_docker_gets_every_id_as_a_word_of_its_own"
  says docker $'aa\nbb\n'
  run docker/docker dstopall
  assert_equals "docker swarm; docker ps -q; docker stop aa bb" "$CALLS" "dstopall"
  run docker/docker drmall
  assert_equals "docker swarm; docker ps -aq; docker rm -f aa bb" "$CALLS" "drmall"
  run docker/docker drmiall
  assert_equals "docker swarm; docker images -q; docker rmi -f aa bb" "$CALLS" "drmiall"
  quiet
  run docker/docker 'dstopall; drmall; drmiall'
  assert_equals "docker swarm; docker ps -q; docker ps -aq; docker images -q" "$CALLS" "nothing there, nothing to do"
  assert_contains "No running containers." "$OUT" "which is said"
  run docker/docker 'dpruneaf; drmall; drmiall' DOTFILES_ALIAS_STRICT_MODE=1
  assert_equals "docker swarm" "$CALLS" "strict mode refuses all three without a terminal"
}

fallbacks() {
  test_start "${NAME}_hashes_without_gnu_tools"
  unstub sha256sum sha1sum sha512sum md5sum
  stubs shasum md5
  run security/crypto-utils 'dot_hash_sha256 f; dot_hash_sha1 f; dot_hash_sha512 f; dot_hash_md5 f'
  assert_equals "shasum -a 256 f; shasum -a 1 f; shasum -a 512 f; md5 f" "$CALLS" "as on macOS"
  stubs sha256sum sha1sum sha512sum md5sum
  unstub shasum md5

  test_start "${NAME}_licences_without_trivy"
  unstub trivy
  run legal/legal scan_licenses_fn
  assert_equals "1|" "$RC|$CALLS" "a failure"
  assert_contains "Install trivy to use scan-licenses." "$OUT" "that says what to do"
  stubs brew uname
  says uname Darwin
  run legal/legal scan_licenses_fn
  assert_equals "uname -s; brew install trivy" "$CALLS" "macOS installs it first"
  unstub brew uname
  stubs trivy
  quiet

  test_start "${NAME}_legal_helpers_say_what_they_need"
  run legal/legal gen_notice_fn
  assert_equals "" "$CALLS" "no package manager, no NOTICE"
  assert_contains "No supported package manager" "$OUT" "which is said"
  : >"$WORK/plain/go.mod"
  run legal/legal gen_notice_fn
  assert_contains "docker run --rm -v $WORK/plain:/src -w /src golang:latest sh -c" "$CALLS" "a Go project is read in a container"
  rm "$WORK/plain/go.mod"
  run legal/legal add_headers_fn GIT_AUTHOR_NAME="A B"
  assert_equals "docker run --rm -v $WORK/plain:/src -w /src ghcr.io/google/addlicense -c <A B> -l mit -v ." "$CALLS" "headers name the author"
  unstub gh
  run legal/legal check_cla_fn
  assert_contains "GitHub CLI (gh) not found." "$OUT" "and gh is asked for"
  stubs gh
}

screens() {
  test_start "${NAME}_clear_and_list"
  run clear/clear 'cd_workspace; print_working_dir'
  assert_equals "$WORK/home/workspace" "$OUT" "cd_workspace goes to ~/workspace"
  mv "$WORK/home/workspace" "$WORK/home/gone"
  run clear/clear 'cd_workspace'
  assert_equals "1|Directory $WORK/home/workspace not found." "$RC|$OUT" "or says that there is none"
  mv "$WORK/home/gone" "$WORK/home/workspace"
  : >"$WORK/plain/seen"
  run clear/clear clear_list_current
  assert_contains "seen" "$OUT" "clear_list_current lists"
  run clear/clear clear_pwd_list
  assert_contains "$WORK/plain" "$OUT" "clear_pwd_list names the folder"
  assert_contains "seen" "$OUT" "and lists it"
  rm "$WORK/plain/seen"
  run clear/clear 'history() { echo past; }; clear_history'
  assert_equals "clear|past" "$CALLS|$OUT" "clear_history shows the history"
}

compliance() {
  test_start "${NAME}_privacy_mode_opts_out"
  run compliance/compliance 'privacy_mode_fn >/dev/null; "$BASE_ENV"' BASE_ENV="$(type -P env)"
  for name in DOTNET_CLI_TELEMETRY_OPTOUT=1 HOMEBREW_NO_ANALYTICS=1 AZURE_CORE_COLLECT_TELEMETRY=0 FUNCTIONS_CORE_TOOLS_TELEMETRY_OPTOUT=1 \
    SAM_CLI_TELEMETRY=0 STRIPE_TELEMETRY_OPTOUT=1 GATSBY_TELEMETRY_DISABLED=1 NEXT_TELEMETRY_DISABLED=1; do
    assert_contains "$name" "$OUT" "for the programs started after it"
  done
}

python_helpers() {
  test_start "${NAME}_python_new_project_makes_the_folders"
  run python/python 'python_new_project "my app"'
  assert_equals "README.md requirements.txt setup.py src/__init__.py tests/__init__.py docs" \
    "$(cd "$WORK/plain/my app" && for f in README.md requirements.txt setup.py src/__init__.py tests/__init__.py docs; do [[ ! -e "$f" ]] || printf '%s ' "$f"; done | sed 's/ $//')" "and files"
  rm -rf "${WORK:?}/plain/my app"
  test_start "${NAME}_python_info_names_the_environment"
  run python/python python_info
  assert_equals "python3 --version; pip3 --version; pip3 list" "$CALLS" "versions and packages"
  assert_contains "None active" "$OUT" "no virtual environment"
  run python/python python_info VIRTUAL_ENV=/v
  assert_contains "Active: /v" "$OUT" "or which"
  # mise installs ruff as a program: `python -m ruff` finds no module then.
  test_start "${NAME}_a_python_tool_that_is_installed_is_run_itself"
  run python/python 'alias black mypy ruff pytest | sed "s/^alias //"'
  assert_equals 4 "$(grep -c "='python -m " <<<"$OUT")" "none of them there: the module"
  stubs black mypy ruff pytest
  run python/python 'alias black mypy ruff pytest 2>/dev/null; true'
  assert_equals "" "$OUT" "all there: no alias hides them"
  unstub black mypy ruff pytest
}

editor() {
  local what want
  test_start "${NAME}_editrc_opens_the_right_file"
  stubs ed1
  while read -r what want; do
    run editor/editor "editrc $what" EDITOR=ed1
    assert_equals "ed1 $WORK/home/$want" "$CALLS" "$what"
  done <<'EOF'
bash .bashrc
zsh .zshrc
vim .config/nvim/init.lua
nvim .config/nvim/init.lua
tmux .tmux.conf
git .gitconfig
ssh .ssh/config
alias .dotfiles/defaults/.chezmoitemplates/aliases
dotfiles .dotfiles
EOF
  run editor/editor "editrc other" EDITOR=ed1
  assert_equals "" "$CALLS" "nothing for another word"
  assert_contains "Usage: editrc" "$OUT" "but the usage"
  stubs nano
  run editor/editor "nanoedit f" EDITOR=nano
  assert_equals "nano -l -S f" "$CALLS" "nanoedit numbers the lines"
}

signing() {
  local git_config="$WORK/home/.gitconfig"
  unstub git
  ln -s "$(type -P git)" "$BASE/git"
  set_to() { git config --file "$git_config" --get "$1"; }
  test_start "${NAME}_signing_wizard_sets_git_up"
  INPUT=$'1\nABC123\n'
  run git/signing enable_signing_fn
  assert_equals "ABC123 true" "$(set_to user.signingkey) $(set_to commit.gpgsign)" "for a GPG key"
  rm -f "$git_config"
  mkdir -p "$WORK/home/.ssh"
  : >"$WORK/home/.ssh/id_ed25519.pub"
  INPUT=$'2\n\n'
  run git/signing enable_signing_fn
  assert_equals "ssh $WORK/home/.ssh/id_ed25519.pub true" \
    "$(set_to gpg.format) $(set_to user.signingkey) $(set_to commit.gpgsign)" "for the usual ssh key"
  rm -f "$git_config"
  for INPUT in $'1\n\n' $'2\n/nowhere.pub\n' $'3\n' ""; do
    run git/signing enable_signing_fn
    assert_file_not_exists "$git_config" "nothing without a key: ${OUT##*$'\n'}"
  done
  INPUT=""
  rm "$BASE/git"
  stubs git
}

identifiers() {
  # In zsh uuid_copy ran `uuid`, its own alias, without end. With this in the
  # alias' place it would be one more word in the answer.
  local tool copy="alias uuid='echo itself #'; uuid_copy"
  test_start "${NAME}_uuid_is_printed_and_copied"
  run uuid/uuid "$copy"
  assert_equals "1|uuid/uuidgen not available" "$RC|$OUT" "without a program it fails"
  stubs uuid
  says uuid $'AB-01\n'
  run uuid/uuid "$copy"
  assert_equals "0|ab-01|uuid" "$RC|$OUT|$CALLS" "in lower case, with no clipboard"
  # Each stand-in here is first in the order: the later ones stay unused.
  for tool in xclip wl-copy clip.exe pbcopy cb; do
    printf '#!/bin/sh\necho "$* $(cat)" >"$SAYS/copied.${0##*/}"\n' >"$STUBS/$tool"
    chmod +x "${STUBS:?}/$tool"
    run uuid/uuid "$copy"
    assert_equals "ab-01" "$(sed 's/.* //' "$WORK/says/copied.$tool" 2>/dev/null)" "$tool gets it"
  done
  assert_equals "-selection clipboard ab-01" "$(cat "$WORK/says/copied.xclip")" "xclip wants the name of the clipboard"
  stubs uuidgen
  says uuidgen $'CD-02\n'
  run uuid/uuid "$copy"
  assert_equals "cd-02" "$OUT" "uuidgen comes first"
  unstub uuid uuidgen xclip wl-copy clip.exe pbcopy cb
  quiet
}

clipboard() {
  local tool copy paste
  test_start "${NAME}_pbcopy_and_pbpaste_on_linux"
  run default/default 'command -v pbcopy pbpaste'
  assert_equals "" "$OUT" "none without a clipboard program"
  while IFS='|' read -r tool copy paste; do
    # shellcheck disable=SC2086 # one or two names
    stubs $tool
    run default/default 'pbcopy; pbpaste'
    assert_equals "$copy; $paste" "$CALLS" "$tool"
    unstub $tool
  done <<'EOF'
wl-copy wl-paste|wl-copy|wl-paste
xclip|xclip -selection clipboard|xclip -selection clipboard -o
xsel|xsel --clipboard --input|xsel --clipboard --output
clip.exe powershell.exe|clip.exe|powershell.exe -NoProfile -Command Get-Clipboard
EOF
  stubs pbcopy wl-copy
  run default/default 'pbcopy'
  assert_equals "pbcopy" "$CALLS" "one that is there is left alone"
  unstub pbcopy wl-copy
  OSTYPE_NOW=darwin24 run default/default 'alias ipinfo'
  assert_contains "ipconfig getpacket en0" "$OUT" "ipinfo without ip, on macOS"
  run system/system 'alias ports'
  assert_contains "netstat -tulan" "$OUT" "ports without ss"
  run default/default clear_asl_logs
  assert_equals "1||[ERROR] This command is macOS-only" "$RC|$CALLS|$OUT" "clear_asl_logs is for macOS"
}

# ls, cat and du draw for a terminal and are themselves in a pipe.
listings() {
  local code drawn piped
  on_terminal() {
    run "$1" 'python3 -I "$PTY" --timeout 20 -- "$SH" -c "$CODE" _ "$OSTYPE" "$2" "$3"' PTY="$REPO_ROOT/tests/framework/pty_run.py" SH="$SH" \
      CODE='OSTYPE="$1"; . "$2"; . "$3"; '"$2"
  }
  ln -sf "$(type -P python3)" "$BASE/python3"
  mv "$STUBS/python3" "$WORK/python3"
  test_start "${NAME}_lists_are_drawn_on_a_terminal"
  stubs eza bat ls cat du
  while IFS='|' read -r code drawn piped; do
    on_terminal modern/modern "$code"
    assert_equals "$drawn" "$CALLS" "$code, on a terminal"
    run modern/modern "$code"
    assert_equals "$piped" "$CALLS" "$code, in a pipe"
  done <<'EOF'
dot_ls f|eza --sort Name --icons --group-directories-first f|ls --color=auto f
dot_ls -- -t|eza --sort Name --icons --group-directories-first -- -t|ls --color=auto -- -t
dot_ls -t f|ls --color=auto -t f|ls --color=auto -t f
dot_ll f|eza -alF --sort Name --icons --group-directories-first f|eza -alF --sort Name --icons --group-directories-first f
dot_ll -t|ls --color=auto -lA -t|ls --color=auto -lA -t
dot_la|eza -a --sort Name --icons --group-directories-first|eza -a --sort Name --icons --group-directories-first
dot_la -S|ls --color=auto -A -S|ls --color=auto -A -S
dot_lt|eza -aT --sort Name --icons --group-directories-first|eza -aT --sort Name --icons --group-directories-first
dot_lr|eza -alF --recurse --sort Name --icons --group-directories-first|eza -alF --recurse --sort Name --icons --group-directories-first
dot_lra|eza -alF --recurse --all --sort Name --icons --group-directories-first|eza -alF --recurse --all --sort Name --icons --group-directories-first
dot_lta|eza -aT --all --sort Name --icons --group-directories-first|eza -aT --all --sort Name --icons --group-directories-first
dot_cat f|bat --paging=never f|cat f
dot_cat -n f|cat -n f|cat -n f
EOF
  unstub eza bat
  run modern/modern 'dot_ll --all; dot_la; dot_lt; dot_lr; dot_lra; dot_lta'
  assert_equals "ls -lA --all; ls -a; ls -R; ls -lAR; ls -lAR; ls -aR" "$CALLS" "ls does it all without eza"
  OSTYPE_NOW=darwin24 run modern/modern 'dot_ls'
  assert_equals "ls" "$CALLS" "with no option that macOS has not"
  on_terminal modern/modern 'dot_cat f'
  assert_equals "cat f" "$CALLS" "cat does it without bat"
  stubs batcat
  on_terminal modern/modern 'dot_cat f'
  assert_equals "batcat --paging=never f" "$CALLS" "which Debian calls batcat"
  for code in "dot_du -s f|du -h -s f" "dot_du -k f|du -k f" "dot_du --si f|du --si f"; do
    on_terminal disk-usage/du "${code%%|*}"
    assert_equals "${code#*|}" "$CALLS" "${code%%|*}, on a terminal"
    run disk-usage/du "${code%%|*}"
    assert_equals "${code%%|*}" "dot_$CALLS" "and as it is in a pipe"
  done
  unstub batcat ls cat du
  mv "$WORK/python3" "$STUBS/python3"
  rm "$BASE/python3"
}

others() {
  test_start "${NAME}_tm_starts_or_joins_tmux"
  stubs tmux
  run tmux/tmux 'tm ls'
  assert_equals "tmux has-session; tmux ls" "$CALLS" "with a session it is tmux"
  says tmux "" 1
  run tmux/tmux tm
  assert_equals "tmux has-session; tmux new-session -d; tmux attach" "$CALLS" "without one it starts one"
  unstub tmux
  quiet
  test_start "${NAME}_macos_trash_and_xcode"
  mkdir -p "$WORK/home/.Trash/x" "$WORK/home/Library/Developer/Xcode/DerivedData/y"
  OSTYPE_NOW=darwin24 run macOS/macos emptytrash
  assert_equals "1|x" "$RC|$(ls "$WORK/home/.Trash")" "the trash stays unless allowed: $OUT"
  OSTYPE_NOW=darwin24 run macOS/macos 'emptytrash; cleanup_xcode' DOTFILES_ENABLE_DANGEROUS_ALIASES=1 DOTFILES_ALIAS_STRICT_MODE=1
  assert_equals "1|x|y" "$RC|$(ls "$WORK/home/.Trash")|$(ls "$WORK/home/Library/Developer/Xcode/DerivedData")" "strict mode asks first"
  OSTYPE_NOW=darwin24 run macOS/macos 'emptytrash; cleanup_xcode' DOTFILES_ENABLE_DANGEROUS_ALIASES=1
  assert_equals "||.Trash" "$(ls "$WORK/home/.Trash")|$(ls "$WORK/home/Library/Developer/Xcode/DerivedData")|$(ls -A "$WORK/home" | grep Trash)" "both are emptied, not removed"
  rm -rf "${WORK:?}/home/.Trash" "${WORK:?}/home/Library"
}

shells=("$BASH")
! zsh="$(type -P zsh)" || shells+=("$zsh")
for SH in "${shells[@]}"; do
  NAME="${SH##*/}"
  check_shell
  docker_lists
  fallbacks
  screens
  compliance
  python_helpers
  editor
  signing
  identifiers
  clipboard
  listings
  others
done

print_summary
