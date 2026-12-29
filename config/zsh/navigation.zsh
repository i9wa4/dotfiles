#!/usr/bin/env zsh
# shellcheck disable=all

# Include HOME in zoxide so Ctrl-G can select it.
export _ZO_EXCLUDE_DIRS=""
eval "$(zoxide init zsh)"

tmux() {
  local session
  if [[ -z $TMUX && $PWD == $HOME && $# == 0 ]] &&
    session=$(panepals dev generate-session-name) &&
    ! command tmux has-session -t "=$session" 2>/dev/null; then
    command tmux new-session -s "$session"
  else
    command tmux "$@"
  fi
}

__zoxide_zi_widget() {
  local session
  local -a repos known missing
  repos=("$HOME" ${(f)"$(ghq list -p)"})
  known=(${(f)"$(zoxide query --list)"}) || return
  missing=("${(@)repos:|known}")
  if (( $#missing )); then
    zoxide add -- "${missing[@]}"
  fi

  if zi ${BUFFER:+"$BUFFER"}; then
    if [[ -n $TMUX ]] && session=$(panepals dev generate-session-name); then
      command tmux rename-session -- "$session" 2>/dev/null || true
    fi
    BUFFER=''
  fi
  zle reset-prompt
}

zle -N zoxide-zi-widget __zoxide_zi_widget
bindkey '^g' zoxide-zi-widget
