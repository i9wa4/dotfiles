#!/usr/bin/env zsh
# shellcheck disable=all
# Check the HOME-relative tmux session names built by config/zsh/zoxide.zsh.
# Run from any directory: zsh scripts/validation/test-tmux-session-name.zsh
emulate -L zsh
setopt err_return no_unset pipe_fail

script_dir=${0:A:h}
zoxide_zsh=${script_dir:h:h}/config/zsh/zoxide.zsh

# The file registers a widget and a key binding; neither works outside zle.
zle() { :; }
bindkey() { :; }
source "$zoxide_zsh"

HOME=/home/test
failures=0

check() {
  local dir="$1" expected="$2" actual
  actual="$(__z_tmux_session_name_for_dir "$dir")"
  if [[ $actual == "$expected" ]]; then
    print -r -- "ok   ${dir} -> ${actual}"
  else
    print -r -- "FAIL ${dir}: expected ${expected}, got ${actual}"
    failures=$(( failures + 1 ))
  fi
}

check_none() {
  local dir="$1"
  if __z_tmux_session_name_for_dir "$dir" >/dev/null; then
    print -r -- "FAIL ${dir}: expected no name"
    failures=$(( failures + 1 ))
  else
    print -r -- "ok   ${dir} -> (no name)"
  fi
}

# Examples from the naming rule.
check /home/test/path/to/dir 'path--to--dir'
check /home/test/ghq/github.com/i9wa4/dotfiles/.worktrees/issue-500-test \
  'ghq--github_com--i9wa4--dotfiles--_worktrees--issue-500-test'
check /home/test/a/b-c 'a--b-c'
check /home/test/a-b/c 'a-b--c'

# Escapes.
check /home/test/a_b 'a%5Fb'
check /home/test/100%/x '100%25--x'
check /home/test/-lead/trail- '%2Dlead--trail%2D'
check /home/test/a--b/c 'a%2D%2Db--c'
check /home/test/a---b 'a%2D%2D%2Db'
check "/home/test/my dir/it's" 'my%20dir--it%27s'
check '/home/test/say "hi"' 'say%20%22hi%22'
check '/home/test/a:b#c' 'a%3Ab%23c'
check /home/test/é '%C3%A9'

# Slashes: a trailing slash and repeated slashes do not add components.
check /home/test/a/b/ 'a--b'
check /home/test/a//b 'a--b'

# No name outside HOME or at HOME itself.
check_none /home/test
check_none /home/test/
check_none /home/tester/x
check_none /elsewhere/x
check_none ''

if (( failures > 0 )); then
  print -r -- "${failures} check(s) failed"
  exit 1
fi
print -r -- "all checks passed"
