#!/usr/bin/env zsh
# shellcheck disable=all

aws() {
  command aws "$@" || return
  if [[ $1 == sso && $2 == login ]]; then
    local -i i=${argv[(i)--profile]}
    if [[ -n $argv[i+1] ]]; then
      export MY_AWS_PROFILE=$argv[i+1]
    fi
  fi
}
