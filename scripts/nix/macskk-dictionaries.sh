#!/usr/bin/env bash
set -euo pipefail

# macSKK reads dictionaries from its sandboxed Documents directory.
dictionary_dir="$HOME/Library/Containers/net.mtgto.inputmethod.macSKK/Data/Documents/Dictionaries"
mkdir -p -- "$dictionary_dir" || {
  printf 'macSKK: cannot create dictionary directory: %s\n' "$dictionary_dir" >&2
  exit 1
}

missing_main=()
missing_emoji=false
for name in SKK-JISYO.L SKK-JISYO.jinmei SKK-JISYO.assoc SKK-JISYO.emoji.utf8; do
  target="$dictionary_dir/$name"
  # A symlink, including a dangling one, is user data and must not be replaced.
  if [[ -e "$target" || -L "$target" ]]; then
    continue
  fi
  if [[ "$name" == SKK-JISYO.emoji.utf8 ]]; then
    missing_emoji=true
  else
    missing_main+=("$name")
  fi
done
if ((${#missing_main[@]} == 0)) && [[ "$missing_emoji" == false ]]; then
  printf 'macSKK dictionaries are already present; existing files were left untouched.\n'
  exit 0
fi

tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/macskk-dict.XXXXXX")"
staged=""
cleanup() {
  local exit_status=$? cleanup_failed=0
  trap - EXIT
  if ! rm -rf -- "$tmp_dir"; then
    printf 'macSKK: failed to remove temporary clone directory: %s\n' "$tmp_dir" >&2
    cleanup_failed=1
  fi
  if [[ -n "$staged" ]] && ! rm -f -- "$staged"; then
    printf 'macSKK: failed to remove staged dictionary: %s\n' "$staged" >&2
    cleanup_failed=1
  fi
  if ((exit_status == 0 && cleanup_failed != 0)); then exit_status=1; fi
  exit "$exit_status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

install_dictionary() {
  local source=$1 target=$2
  [[ -e "$target" || -L "$target" ]] && return 0
  staged="$(mktemp "$dictionary_dir/.macskk-dict.XXXXXX")" || return 1
  cp -- "$source" "$staged" || return 1
  # Hard-link publication is atomic and fails if another writer created target.
  if ! ln -T -- "$staged" "$target" 2>/dev/null; then
    [[ -e "$target" || -L "$target" ]] || return 1
  fi
  rm -f -- "$staged" || return 1
  staged=""
}

# Public clones must ignore user/system Git URL rewrites.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
if ((${#missing_main[@]} > 0)); then
  git -C "$tmp_dir" clone --depth 1 https://github.com/skk-dev/dict skk-dev-dict
  for name in "${missing_main[@]}"; do
    install_dictionary "$tmp_dir/skk-dev-dict/$name" "$dictionary_dir/$name"
  done
fi
if [[ "$missing_emoji" == true ]]; then
  git -C "$tmp_dir" clone --depth 1 https://github.com/uasi/skk-emoji-jisyo skk-emoji-jisyo
  install_dictionary "$tmp_dir/skk-emoji-jisyo/SKK-JISYO.emoji.utf8" "$dictionary_dir/SKK-JISYO.emoji.utf8"
fi
printf 'macSKK dictionary setup completed; existing files were left untouched.\n'
