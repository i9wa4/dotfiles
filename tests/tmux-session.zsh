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
mkdir -p "$HOME/repo/sub" "$HOME/other/sub" "$fixture/outside"
git init -q "$HOME/repo"
git init -q "$HOME/other"
ln -s "$HOME/repo" "$HOME/alias"
ln -s "$fixture/outside" "$HOME/escape"
repo_name=$(__tmux_session_name_for_dir "$HOME/repo")
other_name=$(__tmux_session_name_for_dir "$HOME/other")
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

# Exercise the actual z and zi wrappers with synthetic navigation and tmux.
zoxide() {
  print -r -- '__zoxide_z() { builtin cd -- "$1"; }'
  print -r -- '__zoxide_zi() { builtin cd -- "$1"; }'
}
source "$config_dir/navigation.zsh"
TMUX=fixture
fixture_current_name=manual
fixture_occupied_name=
fixture_renamed_to=
tmux() {
  case "$1:$3" in
    'display-message:#{session_id}') print -r -- '$1' ;;
    'display-message:#{session_name}') print -r -- "$fixture_current_name" ;;
    'list-sessions:#{session_id} #{session_name}')
      print -r -- "\$1 $fixture_current_name"
      [[ -z $fixture_occupied_name ]] || print -r -- "\$2 $fixture_occupied_name"
      ;;
    rename-session:*) fixture_renamed_to="$3" ;;
    *) print -u2 -r -- "Unexpected tmux call: $*"; return 1 ;;
  esac
}

builtin cd "$HOME"
__tmux_session_after_navigation "$PWD" selected-directory
[[ -z $fixture_renamed_to ]]
z "$HOME/repo/sub"
[[ $fixture_renamed_to == "$repo_name" ]]
fixture_renamed_to=
z "$HOME/repo"
[[ -z $fixture_renamed_to ]]
zi "$HOME/other/sub"
[[ $fixture_renamed_to == "$other_name" ]]
fixture_renamed_to=
fixture_occupied_name=$repo_name
z "$HOME/repo/sub"
[[ $PWD == "$HOME/repo/sub" && -z $fixture_renamed_to ]]
fixture_occupied_name=
fixture_current_name=$other_name
zi "$HOME/other/sub"
[[ -z $fixture_renamed_to ]]
fixture_current_name=manual
z "$HOME/alias/sub"
[[ $fixture_renamed_to == "$alias_name" ]]
fixture_renamed_to=
fixture_occupied_name=$repo_name
z "$HOME/repo/sub"
[[ $PWD == "$HOME/repo/sub" && -z $fixture_renamed_to ]]
fixture_occupied_name=
previous_dir=$PWD
builtin cd "$HOME/escape"
__tmux_session_after_navigation "$previous_dir" selected-directory
[[ $fixture_renamed_to == "$escape_name" ]]
previous_dir=$PWD
builtin cd "$HOME"
__tmux_session_after_navigation "$previous_dir" selected-directory
[[ $fixture_renamed_to == "$(__tmux_session_name_for_dir "$HOME")" ]]
print 'Shared naming and navigation checks passed'
