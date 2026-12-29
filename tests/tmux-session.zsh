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

# Use a synthetic database and picker to exercise Ctrl-G without a terminal.
ghq() { print -rl -- "$HOME/repo" "$HOME/new repo" }
zoxide() {
  case "$1" in
    init) print -r -- 'z() { builtin cd -- "$1"; }
      zi() { [[ -n $selection ]] && builtin cd -- "$selection"; }' ;;
    query) print -rl -- "$HOME/repo" "${added[@]}" ;;
    add)
      [[ $# == 4 && $2 == -- && $3 == "$HOME" && $4 == "$HOME/new repo" && $#added == 0 ]] || exit 1
      added=("$3" "$4")
      ;;
  esac
}
zle() { : }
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

added=()
selection="$HOME/other/sub"
z "$HOME/repo"
zi
[[ -z $fixture_renamed_to && $#added == 0 ]]

BUFFER=''
selection="$HOME/alias/sub"
__zoxide_zi_widget
[[ $added[2] == "$HOME/new repo" && $fixture_renamed_to == "$alias_name--sub" ]]

fixture_renamed_to=
fixture_occupied_name=$repo_name
selection="$HOME/repo"
__zoxide_zi_widget
[[ $PWD == "$selection" && -z $fixture_renamed_to ]]

fixture_occupied_name=
selection="$HOME"
__zoxide_zi_widget
[[ ${_ZO_EXCLUDE_DIRS-unset} == "" && $PWD == "$HOME" ]]
[[ $fixture_renamed_to == "$(__tmux_session_name_for_dir "$HOME")" ]]

fixture_renamed_to=
BUFFER=keep
selection=''
__zoxide_zi_widget
[[ $BUFFER == keep && -z $fixture_renamed_to ]]
print 'Shared naming and navigation checks passed'
