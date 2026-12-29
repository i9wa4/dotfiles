#!/usr/bin/env zsh
# shellcheck disable=all
# Session names follow Git roots for z and zi, and the selected directory for Ctrl-G.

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
__tmux_session_name_from_paths() {
  emulate -L zsh
  local -x LC_ALL=C.UTF-8
  setopt multibyte
  local dir="$1" home="$2" relative="" component initial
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

__tmux_session_name_for_dir() {
  emulate -L zsh
  local dir="$1" home="$HOME"
  [[ $dir == /* && $home == /* && -d $dir && -d $home ]] || return 1
  __tmux_session_name_from_paths "${dir:a}" "${home:a}"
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
  local dir="$1"
  [[ -n $TMUX && -n $dir ]] || return 0

  local session
  session="$(__tmux_session_name_for_dir "$dir")" || return 0

  local current_id current_name session_id session_name
  current_id="$(tmux display-message -p '#{session_id}' 2>/dev/null)" || return 0
  current_name="$(tmux display-message -p '#{session_name}' 2>/dev/null)" || return 0
  [[ $current_name == "$session" ]] && return 0

  # Keep the existing name when another session already uses the new one.
  while IFS=' ' read -r session_id session_name; do
    if [[ $session_name == "$session" && $session_id != "$current_id" ]]; then
      return 0
    fi
  done < <(tmux list-sessions -F '#{session_id} #{session_name}' 2>/dev/null)

  tmux rename-session -- "$session" 2>/dev/null || true
  return 0
}

# Verify the Git boundary physically, then return its visible spelling.
__tmux_session_git_root() {
  local visible="$1" git_root
  git_root=$(git -C "$visible" rev-parse --show-toplevel 2>/dev/null) || return 1
  while [[ ${visible:A} != "${git_root:A}" ]]; do
    [[ $visible != / ]] || return 1
    visible=${visible:h}
  done
  print -r -- "$visible"
}

# Called only after a navigation command has changed the current directory.
__tmux_session_after_navigation() {
  local previous_dir="$1" mode="${2-}" previous_root root
  [[ $PWD == "$previous_dir" ]] && return 0
  if [[ $mode == selected-directory ]]; then
    __tmux_rename_for_dir "$PWD"
    return 0
  fi
  root="$(__tmux_session_git_root "$PWD")" || return 0
  previous_root="$(__tmux_session_git_root "$previous_dir")" || previous_root=""
  [[ $root == "$previous_root" ]] && return 0
  __tmux_rename_for_dir "$root"
  return 0
}
