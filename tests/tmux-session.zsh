#!/usr/bin/env zsh
# shellcheck disable=all
set -e

config_dir="$1"
source "$config_dir/tmux-session.zsh"

assert_name() {
  local home="$1" dir="$2" expected="$3" actual
  actual=$(__tmux_session_name_from_paths "$dir" "$home")
  if [[ $actual != "$expected" ]]; then
    print -u2 -r -- "$home : $dir : expected $expected, got $actual"
    return 1
  fi
}

# Shared ordinary-length label fixture for Dotfiles #663 and PanePals #1229.
rows=$(jq -er '.[] | @tsv' "$2")
while IFS=$'\t' read -r home relative expected; do
  dir=$home
  [[ $relative == '~' ]] || dir="${home%/}${relative#\~}"
  assert_name "$home" "$dir" "$expected"
done <<<"$rows"
if __tmux_session_name_from_paths /rootish /root || __tmux_session_name_from_paths $'/\xff' $'/\xff'; then
  print -u2 'Unexpected name outside HOME or with invalid initials'
  exit 1
fi

fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
export HOME="$fixture/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$HOME/repo/sub" "$fixture/outside"
ln -s "$HOME/repo" "$HOME/alias"
ln -s "$fixture/outside" "$HOME/escape"
repo_name=$(__tmux_session_name_for_dir "$HOME/repo")
alias_name=$(__tmux_session_name_for_dir "$HOME/alias")
escape_name=$(__tmux_session_name_for_dir "$HOME/escape")
[[ $alias_name != "$repo_name" ]]
[[ $alias_name == "$(__tmux_session_name_for_dir "$HOME")--alias" ]]
[[ $escape_name == "$(__tmux_session_name_for_dir "$HOME")--escape" ]]
alias_path="$HOME/alias"
repo_path="$HOME/repo"
escape_path="$HOME/escape"
outside_path="$fixture/outside"
[[ ${alias_path:A} == ${repo_path:A} && ${escape_path:A} == ${outside_path:A} ]]
print -r -- "Inside HOME: visible alias $alias_name, visible target $repo_name"
print -r -- "Link to outside HOME: visible label $escape_name"
if __tmux_session_name_for_dir "$fixture/outside"; then
  print -u2 'Unexpected name for direct HOME-external path'
  exit 1
fi
print 'Direct HOME-external path: no session name'
