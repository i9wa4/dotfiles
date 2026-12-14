#!/usr/bin/env zsh
# shellcheck disable=all
# Check the rows config/zsh/zoxide.zsh builds for the z, zi and Ctrl-G pickers.
# Run from any directory: zsh scripts/validation/test-z-query-paths.zsh
emulate -L zsh
setopt err_return no_unset pipe_fail

script_dir=${0:A:h}
zoxide_zsh=${script_dir:h:h}/config/zsh/zoxide.zsh

# The file registers a widget and a key binding; neither works outside zle.
zle() { :; }
bindkey() { :; }
source "$zoxide_zsh"

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/z-query-paths.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT
mkdir -p "$work_dir/unvisited-a" "$work_dir/visited-b" "$work_dir/unvisited-d" \
  "$work_dir/only-in-zoxide-c" "$work_dir/with space"

# Fake data. Defined after sourcing so they replace the real commands.
zoxide_output=""
ghq_output=""
zoxide() { print -r -- "$zoxide_output"; }
ghq() { print -r -- "$ghq_output"; }

failures=0

check() {
  local name="$1" expected="$2" actual
  actual="$(__z_query_paths)"
  if [[ $actual == "$expected" ]]; then
    print -r -- "ok   ${name}"
  else
    print -r -- "FAIL ${name}"
    print -r -- "  expected:"
    print -r -- "$expected" | sed 's/^/    /'
    print -r -- "  actual:"
    print -r -- "$actual" | sed 's/^/    /'
    failures=$(( failures + 1 ))
  fi
}

# Unvisited ghq repositories come first. Visited ones keep zoxide's order and
# scores. A repository listed by both appears once, at its zoxide position.
zoxide_output="  50.0 ${work_dir}/visited-b
  12.5 ${work_dir}/only-in-zoxide-c"
ghq_output="${work_dir}/unvisited-a
${work_dir}/visited-b
${work_dir}/unvisited-d"
check "unvisited first, zoxide order and scores kept, no duplicates" \
"0 ${work_dir}/unvisited-a
0 ${work_dir}/unvisited-d
  50.0 ${work_dir}/visited-b
  12.5 ${work_dir}/only-in-zoxide-c"

# A ghq path that is not a directory is left out; a path with a space is kept.
ghq_output="${work_dir}/missing
${work_dir}/with space
${work_dir}/visited-b"
check "missing directory skipped, path with a space kept" \
"0 ${work_dir}/with space
  50.0 ${work_dir}/visited-b
  12.5 ${work_dir}/only-in-zoxide-c"

# A path repeated by ghq is listed once.
ghq_output="${work_dir}/unvisited-a
${work_dir}/unvisited-a"
check "repeated ghq path listed once" \
"0 ${work_dir}/unvisited-a
  50.0 ${work_dir}/visited-b
  12.5 ${work_dir}/only-in-zoxide-c"

# zoxide has no history yet: every ghq repository is listed.
zoxide_output=""
ghq_output="${work_dir}/unvisited-a
${work_dir}/unvisited-d"
check "empty zoxide history" \
"0 ${work_dir}/unvisited-a
0 ${work_dir}/unvisited-d"

# ghq lists nothing: zoxide rows are unchanged.
zoxide_output="  50.0 ${work_dir}/visited-b"
ghq_output=""
check "empty ghq list" "  50.0 ${work_dir}/visited-b"

# Both empty: no rows.
zoxide_output=""
ghq_output=""
check "both empty" ""

# The pickers strip the score with the same sed expression; the rows must
# still give back the bare path.
zoxide_output="  50.0 ${work_dir}/visited-b"
ghq_output="${work_dir}/unvisited-a"
stripped="$(__z_query_paths | sed 's/^[[:space:]]*[0-9][0-9.]*[[:space:]]*//')"
expected_paths="${work_dir}/unvisited-a
${work_dir}/visited-b"
if [[ $stripped == "$expected_paths" ]]; then
  print -r -- "ok   the picker's sed strip gives bare paths"
else
  print -r -- "FAIL the picker's sed strip gives bare paths"
  failures=$(( failures + 1 ))
fi

if (( failures > 0 )); then
  print -r -- "${failures} check(s) failed"
  exit 1
fi
print -r -- "all checks passed"
