#!/usr/bin/env zsh
# shellcheck disable=all

# Include HOME in zoxide so Ctrl-G can select it.
export _ZO_EXCLUDE_DIRS=""
eval "$(zoxide init zsh)"

__zoxide_zi_widget() {
  local -a repos known missing
  repos=("$HOME" ${(f)"$(ghq list -p)"})
  known=(${(f)"$(zoxide query --list)"}) || return
  missing=("${(@)repos:|known}")
  if (( $#missing )); then
    zoxide add -- "${missing[@]}"
  fi

  if zi ${BUFFER:+"$BUFFER"}; then
    __tmux_rename_for_dir "$PWD"
    BUFFER=''
  fi
  zle reset-prompt
}

zle -N zoxide-zi-widget __zoxide_zi_widget
bindkey '^g' zoxide-zi-widget
