# With the alias_wrapper feature on, `alias` alone on a terminal draws a table
# (gum). In a pipe, with arguments, without gum, or when gum cannot draw it,
# this is zsh's own alias.
[[ "${DOTFILES_ALIAS_WRAPPER:-0}" == 1 ]] || return 0

# _alias_rows: every alias as a line of CSV, quoted, sorted by name.
_alias_rows() {
  local name
  local -A all=("${(@kv)aliases}" "${(@kv)galiases}")
  for name in "${(@ko)all}"; do
    print -r -- "\"${name//\"/\"\"}\",\"${${all[$name]//\"/\"\"}//$'\n'/ }\""
  done
}

alias_wrapper() {
  if (( $# == 0 )) && [[ -t 1 ]] && (( $+commands[gum] )); then
    _alias_rows | command gum table --print --columns "Alias,Command" --widths 15,60 \
      --border rounded 2>/dev/null && return 0
  fi
  builtin alias "$@"
}
alias alias=alias_wrapper
