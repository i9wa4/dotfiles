#!/usr/bin/env zsh
# shellcheck disable=all
# Session names follow Git roots for z and zi, and the selected directory for Ctrl-G.

# Encode one HOME-relative path component for a tmux session name.
# "." becomes "_". Letters, digits and single internal hyphens stay as they are.
# Every other byte becomes %XX, including "_", "%", hyphens at either end or in
# a run of two or more, and bytes that are not ASCII letters or digits.
__tmux_encode_component() {
  emulate -L zsh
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

# Print the tmux session name for a directory under HOME.
# Return 1 when the directory is HOME itself or is not under HOME.
__tmux_session_name_for_dir() {
  emulate -L zsh
  local dir="$1" home=${HOME%/}
  [[ -n $home && $dir == "$home"/?* ]] || return 1

  local -a components encoded
  local component
  components=(${(s:/:)${dir#"$home"/}})
  (( ${#components} > 0 )) || return 1

  for component in "${components[@]}"; do
    encoded+=("$(__tmux_encode_component "$component")")
  done

  print -rn -- "${(j:--:)encoded}"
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

# Track the current Git worktree root without changing the session at startup.
__tmux_session_git_root() {
  git -C "$PWD" rev-parse --show-toplevel 2>/dev/null
}

# Called only after a navigation command has changed the current directory.
__tmux_session_after_navigation() {
  local previous_dir="$1" mode="${2-}" previous_root root
  [[ $PWD == "$previous_dir" ]] && return 0
  if [[ $mode == selected-directory ]]; then
    __tmux_rename_for_dir "$PWD"
    return 0
  fi
  root="$(__tmux_session_git_root)" || return 0
  previous_root="$(git -C "$previous_dir" rev-parse --show-toplevel 2>/dev/null)" || previous_root=""
  [[ $root == "$previous_root" ]] && return 0
  __tmux_rename_for_dir "$root"
  return 0
}
