#!/usr/bin/env zsh
# shellcheck disable=all

if command -v zoxide &>/dev/null; then
  eval "$(zoxide init zsh)"

  z() {
    local previous_dir=$PWD return_code
    __zoxide_z "$@"
    return_code=$?
    if (( return_code == 0 )); then
      __tmux_session_after_navigation "$previous_dir"
    fi
    return $return_code
  }

  zi() {
    local previous_dir=$PWD return_code
    __zoxide_zi "$@"
    return_code=$?
    if (( return_code == 0 )); then
      __tmux_session_after_navigation "$previous_dir"
    fi
    return $return_code
  }
fi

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

__zoxide_zi_widget() {
  local selected_path
  selected_path="$(
    __z_query_paths |
      fzf --layout=reverse --scheme=path --nth=2.. --height='~15' --query="$BUFFER"
  )" || {
    local fzf_status=$?
    zle reset-prompt
    return $fzf_status
  }

  if [[ -z "$selected_path" ]]; then
    zle reset-prompt
    return 1
  fi

  selected_path="$(printf '%s' "$selected_path" | sed 's/^[[:space:]]*[0-9][0-9.]*[[:space:]]*//')"
  BUFFER="cd ${(q)selected_path} && __tmux_session_after_navigation ${(q)PWD} selected-directory"
  zle reset-prompt
  zle accept-line
}

zle -N zoxide-zi-widget __zoxide_zi_widget
bindkey "^g" zoxide-zi-widget
