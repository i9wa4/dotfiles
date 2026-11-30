#!/usr/bin/env bash
set -euo pipefail
trap 'printf "composed git-hooks regression failed at line %s: %s\n" "$LINENO" "$BASH_COMMAND" >&2' ERR

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
test_root="$(mktemp -d)"
trap 'rm -rf -- "$test_root"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

repo="$test_root/repo"
linked="$test_root/linked"
custom_hooks="$test_root/custom-hooks"
mkdir -p "$custom_hooks"
git init -q "$repo"
git -C "$repo" -c user.name=Test -c user.email=test@example.invalid commit --allow-empty -qm seed
git -C "$repo" worktree add -q -b linked "$linked"
cat >"$custom_hooks/pre-commit" <<'CUSTOM_HOOK'
#!/usr/bin/env bash
printf 'custom ran\n' >> "$TEST_CUSTOM_HOOK_LOG"
CUSTOM_HOOK
chmod +x "$custom_hooks/pre-commit"
export TEST_CUSTOM_HOOK_LOG="$test_root/custom-hook.log"

enter_shell() {
  (cd "$linked" && nix develop "$repo_root#default" --command true)
}

# A missing generated config symlink must not let the installer clear a local
# custom path before repair can inspect it.
git -C "$repo" config --local core.hooksPath "$custom_hooks"
enter_shell
[[ "$(git -C "$linked" config --local --get core.hooksPath)" == "$custom_hooks" ]]
[[ ! -e "$linked/.pre-commit-config.yaml" ]]
(cd "$linked" && git hook run pre-commit)
[[ "$(wc -l <"$TEST_CUSTOM_HOOK_LOG")" -eq 1 ]]

# A stale generated symlink must not shadow a custom global path with a local
# installer value, even on repeated shell entry.
ln -s "$test_root/stale-config.yaml" "$linked/.pre-commit-config.yaml"
git -C "$repo" config --local --unset core.hooksPath
export GIT_CONFIG_GLOBAL="$test_root/global-config"
git config --global core.hooksPath "$custom_hooks"
for _ in 1 2; do
  enter_shell
  if git -C "$linked" config --local --get core.hooksPath >/dev/null; then
    printf 'shell entry unexpectedly wrote a local hook path\n' >&2
    exit 1
  fi
  [[ "$(readlink "$linked/.pre-commit-config.yaml")" == "$test_root/stale-config.yaml" ]]
done
(cd "$linked" && git hook run pre-commit)
[[ "$(wc -l <"$TEST_CUSTOM_HOOK_LOG")" -eq 2 ]]

# The same composed path must preserve a custom value supplied by includeIf.
export GIT_CONFIG_GLOBAL="$test_root/global-include-config"
included_config="$test_root/included-config"
git config --file "$included_config" core.hooksPath "$custom_hooks"
linked_git_dir="$(git -C "$linked" rev-parse --absolute-git-dir)"
git config --global "includeIf.gitdir:$linked_git_dir.path" "$included_config"
[[ "$(git -C "$linked" config --get core.hooksPath)" == "$custom_hooks" ]]
enter_shell
if git -C "$linked" config --local --get core.hooksPath >/dev/null; then
  printf 'shell entry unexpectedly shadowed includeIf hooks\n' >&2
  exit 1
fi
[[ "$(readlink "$linked/.pre-commit-config.yaml")" == "$test_root/stale-config.yaml" ]]
(cd "$linked" && git hook run pre-commit)
[[ "$(wc -l <"$TEST_CUSTOM_HOOK_LOG")" -eq 3 ]]

# An explicit empty local value must also survive first-entry installation.
git -C "$repo" config --local core.hooksPath ''
rm -- "$linked/.pre-commit-config.yaml"
enter_shell
git -C "$linked" config --local --get core.hooksPath >/dev/null
[[ "$(git -C "$linked" config --local --get core.hooksPath)" == '' ]]
[[ ! -e "$linked/.pre-commit-config.yaml" ]]

printf 'composed git-hooks regression: pass\n'
