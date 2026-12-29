#!/usr/bin/env zsh
# shellcheck disable=all

precmd() {
  local dir=${PWD#"$HOME/ghq/github.com/"} repo
  dir=${dir/#"$HOME"/\~}
  repo=$(command repo-status 2>/dev/null) || true
  PROMPT=$'\n'"${MY_AWS_PROFILE:+🔶$MY_AWS_PROFILE}[%D{%Y-%m-%d %H:%M:%S}] %S[$dir]%s${repo:+ $repo}"$'\n$ '
}
