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

# Load only the standard Ctrl-R history picker.
FZF_CTRL_R_OPTS='--exact --no-sort -i --height=~40%'
FZF_CTRL_T_COMMAND='' FZF_ALT_C_COMMAND='' source "$(fzf-share)/key-bindings.zsh"
