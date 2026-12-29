#!/usr/bin/env zsh
# shellcheck disable=all

__history_fzf_widget() {
  local selected
  fc -RI 2>/dev/null
  {
    selected=$(fc -lnr 1 2>/dev/null |
      awk 'length($0) && !seen[$0]++' |
      fzf --scheme=history --layout=reverse --height='~40%' --query="$LBUFFER") || return
    if [[ -n $selected ]]; then
      BUFFER=$selected
      CURSOR=$#BUFFER
    fi
  } always {
    zle reset-prompt
  }
}

if command -v fzf &>/dev/null; then
  zle -N history-fzf-widget __history_fzf_widget
  bindkey "^r" history-fzf-widget
else
  bindkey "^r" history-incremental-search-backward
fi
