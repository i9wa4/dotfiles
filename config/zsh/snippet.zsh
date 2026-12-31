#!/usr/bin/env zsh
# shellcheck disable=all

typeset -ga __snippet_rows=()
typeset -gA __snippet_bodies=() __snippet_contexts=()

__snippet_add() {
  local row
  printf -v row '%-12s %s\t%s' "$2" "$1" "$3"
  __snippet_rows+=("$row")
  __snippet_bodies[$2]=$3
  __snippet_contexts[$2]=$4
}

if command ls --time-style=long-iso -d . >/dev/null 2>&1; then
  __snippet_ll_body='ls -aFlv --color=always --time-style=long-iso -h'
else
  __snippet_ll_body='/bin/ls -aFlv --color=always -D "%Y-%m-%d %H:%M:%S" -h'
fi
__snippet_add "ll" "ll" "$__snippet_ll_body" ""
unset __snippet_ll_body
__snippet_add "(AWS) profile" "p" "--profile \$(aws configure list-profiles | fzf)" "^aws[[:space:]]"
__snippet_graph="log --graph --format='%C(auto)%h%C(auto)%d %C(auto)%s%n%C(brightblack)[%ai] %C(green)<%an> %C(brightblack)<%ae>' --name-status"
__snippet_add "(Git) graph --all" "la" "$__snippet_graph --all" "^git[[:space:]]"
__snippet_add "(Git) graph" "lo" "$__snippet_graph" "^git[[:space:]]"
unset __snippet_graph
__snippet_add "(ghq) update" "gup" "ghq list | ghq get --update --parallel && ghq-repo-status" ""
__snippet_add "(macOS) caffeinate" "caffeinate" "sudo pmset disablesleep" ""
__snippet_add "(vde-layout) main" "vm" "vde-layout main" ""

__snippet_expand() {
  local keyword="${LBUFFER##*[[:space:]]}"
  [[ -n $keyword && -n ${__snippet_bodies[$keyword]} ]] || return 1
  [[ $LBUFFER =~ ${__snippet_contexts[$keyword]} ]] || return 1
  LBUFFER="${LBUFFER%"$keyword"}${__snippet_bodies[$keyword]}${1:-}"
}

__snippet_magic_space() {
  if __snippet_expand " "; then
    zle redisplay
  else
    zle self-insert
  fi
}

__snippet_accept_line() {
  __snippet_expand
  zle accept-line
}

__snippet_insert() {
  local selected
  {
    selected=$(print -rl -- "${__snippet_rows[@]}" |
      fzf --layout=reverse --height='~50%' --prompt='snippet> ' \
        --delimiter=$'\t' --with-nth=1 --preview='printf "%s\n" {2}' \
        --preview-window='down,3,wrap') || return
    [[ -n $selected ]] || return 1
    LBUFFER+="${selected#*$'\t'}"
  } always {
    zle reset-prompt
  }
}

zle -N snippet-magic-space __snippet_magic_space
zle -N snippet-accept-line __snippet_accept_line
zle -N snippet-insert __snippet_insert

bindkey " " snippet-magic-space
bindkey "^m" snippet-accept-line
bindkey "^x^i" snippet-insert
