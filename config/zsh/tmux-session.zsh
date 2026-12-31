#!/usr/bin/env zsh
# shellcheck disable=all

# Encode one HOME-relative path component for a tmux session name.
# "." becomes "_". Letters, digits and single internal hyphens stay as they are.
# Every other byte becomes %XX, including "_", "%", hyphens at either end or in
# a run of two or more, and bytes that are not ASCII letters or digits.
__tmux_encode_component() {
  emulate -L zsh
  local -x LC_ALL=C
  unsetopt multibyte
  local component="$1" encoded="" char previous next
  local -i index length=${#component}

  for (( index = 1; index <= length; index++ )); do
    char=${component[index]}
    case $char in
      [A-Za-z0-9])
        encoded+=$char
        ;;
      .)
        encoded+=_
        ;;
      -)
        previous=${component[index-1]}
        next=${component[index+1]}
        if [[ -n $previous && -n $next && $previous != - && $next != - ]]; then
          encoded+=-
        else
          encoded+=%2D
        fi
        ;;
      *)
        encoded+=$(printf '%%%02X' $(( #char )))
        ;;
    esac
  done

  print -rn -- "$encoded"
}

# Name the visible HOME path or a descendant using the HOME initials and encoded suffix.
__tmux_session_name_for_dir() {
  emulate -L zsh
  local -x LC_ALL=C.UTF-8
  setopt multibyte
  local dir="${1:a}" home="${HOME:a}" relative="" component initial
  local -a encoded

  case "$dir" in
    "$home") ;;
    "${home%/}"/?*) relative=${dir#"${home%/}"/} ;;
    *) return 1 ;;
  esac

  for component in ${(s:/:)home}; do
    initial=${component[1]}
    [[ $initial != [[:INVALID:][:INCOMPLETE:]] ]] || return 1
    encoded+=("$(__tmux_encode_component "$initial")")
  done
  for component in ${(s:/:)relative}; do
    encoded+=("$(__tmux_encode_component "$component")")
  done

  if (( ${#encoded} == 0 )); then
    print -rn -- '%00'
  else
    print -rn -- "${(j:--:)encoded}"
  fi
}

# The managed interactive shell names simple, unnamed launches at HOME.
# Explicit arguments and existing sessions retain tmux's own behavior.
tmux() {
  if [[ -z $TMUX && -n $HOME && ${PWD:a} == ${HOME:a} ]] &&
    { (( $# == 0 )) || [[ ${1-} == (new|new-session) && ( $# == 1 || ( $# == 2 && $2 == -d ) ) ]]; }; then
    local session
    if session=$(__tmux_session_name_for_dir "$PWD") &&
      ! command tmux has-session -t "=$session" 2>/dev/null; then
      command tmux new-session -s "$session" "${@:2}"
      return
    fi
  fi
  command tmux "$@"
}

__tmux_rename_for_dir() {
  [[ -n $TMUX ]] || return 0
  local session
  session=$(__tmux_session_name_for_dir "$1") || return 0
  command tmux has-session -t "=$session" 2>/dev/null && return 0
  command tmux rename-session -- "$session" 2>/dev/null || true
}
