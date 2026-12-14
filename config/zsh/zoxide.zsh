#!/usr/bin/env zsh
# shellcheck disable=all

if command -v zoxide &>/dev/null; then
  eval "$(zoxide init zsh --no-cmd)"
fi

# Encode one HOME-relative path component for a tmux session name.
# "." becomes "_". Letters, digits and single internal hyphens stay as they are.
# Every other byte becomes %XX, including "_", "%", hyphens at either end or in
# a run of two or more, and bytes that are not ASCII letters or digits.
__z_tmux_encode_component() {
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
__z_tmux_session_name_for_dir() {
  emulate -L zsh
  local dir="$1" home=${HOME%/}
  [[ -n $home && $dir == "$home"/?* ]] || return 1

  local -a components encoded
  local component
  components=(${(s:/:)${dir#"$home"/}})
  (( ${#components} > 0 )) || return 1

  for component in "${components[@]}"; do
    encoded+=("$(__z_tmux_encode_component "$component")")
  done

  print -rn -- "${(j:--:)encoded}"
}

__z_tmux_rename_for_dir() {
  local dir="$1"
  [[ -n $TMUX && -n $dir ]] || return 0

  local session
  session="$(__z_tmux_session_name_for_dir "$dir")" || return 0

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

# Print "<score> <path>" rows for the pickers. ghq repositories that zoxide has
# never seen come first, so they show without typing a query; zoxide's own rows
# follow in its order with their scores. Each path appears once.
__z_query_paths() {
  local ghq_path zoxide_rows ghq_rows
  zoxide_rows="$(zoxide query --list --score 2>/dev/null || true)"
  ghq_rows="$(
    ghq list -p 2>/dev/null | while IFS= read -r ghq_path; do
      if [[ -d $ghq_path ]]; then
        printf '0 %s\n' "$ghq_path"
      fi
    done
  )"

  {
    print -r -- "$zoxide_rows"
    print -r -- '--ghq--'
    print -r -- "$ghq_rows"
  } | awk '
    function path_of(row,    path) {
      path = row
      sub(/^[[:space:]]*[0-9][0-9.]*[[:space:]]+/, "", path)
      return path
    }
    $0 == "--ghq--" { in_ghq = 1; next }
    !in_ghq {
      path = path_of($0)
      if (path != "" && !(path in known)) {
        known[path] = 1
        rows[++count] = $0
      }
      next
    }
    {
      path = path_of($0)
      if (path != "" && !(path in known)) {
        known[path] = 1
        print
      }
    }
    END {
      for (i = 1; i <= count; i++) print rows[i]
    }
  '
}

__z_unique_ghq_path() {
  local query="$1" ghq_path repo_name exact_path candidate_path
  local exact_count=0 candidate_count=0

  while IFS= read -r ghq_path; do
    [[ -d $ghq_path ]] || continue
    repo_name=${ghq_path:t}
    if [[ $repo_name == "$query" ]]; then
      (( ++exact_count ))
      exact_path=$ghq_path
    fi
    if [[ $repo_name == *"$query"* ]]; then
      (( ++candidate_count ))
      candidate_path=$ghq_path
    fi
  done < <(ghq list -p 2>/dev/null)

  if (( exact_count == 1 )); then
    print -r -- "$exact_path"
  elif (( exact_count == 0 && candidate_count == 1 )); then
    print -r -- "$candidate_path"
  else
    return 1
  fi
}

__z_cd() {
  cd "$@" || return $?
  __z_tmux_rename_for_dir "$PWD"
  return 0
}

zi() {
  local selected_path
  selected_path="$(
    __z_query_paths |
      fzf --layout=reverse --scheme=path --nth=2.. --query="$*"
  )" || return $?

  [[ -n "$selected_path" ]] || return 1
  selected_path="$(printf '%s' "$selected_path" | sed 's/^[[:space:]]*[0-9][0-9.]*[[:space:]]*//')"
  __z_cd "$selected_path"
}

__zoxide_zi_widget() {
  local selected_path
  selected_path="$(
    __z_query_paths |
      fzf --layout=reverse --scheme=path --nth=2.. --height='~15' --query="$BUFFER"
  )" || {
    zle reset-prompt
    return $?
  }

  if [[ -z "$selected_path" ]]; then
    zle reset-prompt
    return 1
  fi

  selected_path="$(printf '%s' "$selected_path" | sed 's/^[[:space:]]*[0-9][0-9.]*[[:space:]]*//')"
  BUFFER="cd ${(q)selected_path}"
  zle reset-prompt
  zle accept-line
  __z_tmux_rename_for_dir "$selected_path"
}

zle -N zoxide-zi-widget __zoxide_zi_widget
bindkey "^g" zoxide-zi-widget

z() {
  if [[ "$#" -eq 0 ]]; then
    zi
    return $?
  fi

  if [[ "$#" -eq 1 ]]; then
    if [[ "$1" == "-" ]]; then
      __z_cd - || return $?
      return $?
    fi

    if [[ -d "$1" ]]; then
      __z_cd "$1" || return $?
      return $?
    fi

    local target_path
    if target_path="$(zoxide query --exclude "$PWD" -- "$1" 2>/dev/null)" && [[ -n $target_path ]]; then
      __z_cd "$target_path"
      return $?
    fi

    if target_path="$(__z_unique_ghq_path "$1")"; then
      __z_cd "$target_path"
      return $?
    fi

    zi "$1"
    return $?
  fi

  zi "$@"
}
