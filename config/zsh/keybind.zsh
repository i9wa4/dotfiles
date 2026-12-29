#!/usr/bin/env zsh
# shellcheck disable=all

bindkey -e
bindkey '\e[3~' delete-char

# Stash current buffer, auto-restore after next command
bindkey '^q' push-line-or-edit

# Edit Command Line
autoload -Uz edit-command-line
zle -N edit-command-line
edit_current_line() {
  EDITOR="vim -c 'normal\! G$' -c 'setfiletype zsh'" \
    zle edit-command-line
}
zle -N edit_current_line
bindkey '^x^e' edit_current_line

# Use fzf for history and file insertion. Ctrl-G handles directory changes.
FZF_CTRL_R_OPTS='--exact --no-sort -i --height=~40%'
FZF_ALT_C_COMMAND='' source "$(fzf-share)/key-bindings.zsh"
