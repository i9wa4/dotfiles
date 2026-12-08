#!/usr/bin/env bash
# Check the generated allowed-command lookup (allowed-bash-commands.txt).
# Run from anywhere inside the repository; needs nix. Renders the file with
# nix eval, then checks that its hand-written parts agree with the deny list
# and with the hook. It only reads files and changes no allow or deny decision.
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
hook_source="$repo_root/nix/home-manager/agents/scripts/pretooluse-deny-bash.sh"

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

lookup=$(
  nix eval --impure --raw --expr "
    let
      flake = builtins.getFlake \"$repo_root\";
      pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
      denied = import $repo_root/nix/home-manager/agents/shared/bash-commands-denied.nix { inherit pkgs; };
    in
    builtins.readFile denied.claudeCode.lookupFile
  "
) || fail "the lookup file does not render"
[[ -n $lookup ]] || fail "the lookup file is empty"

# Section 2: the examples must not be commands that section 3 denies.
section2=$(grep '^2\. Needs the approver:' <<<"$lookup") || fail "section 2 not found"
examples=${section2#*for example }
examples=${examples%%, test runners*}
[[ -n $examples && $examples != "$section2" ]] || fail "section 2 examples not found"

denied_argv=$(sed -n '/^3\. /,$p' <<<"$lookup" | grep '^- ' | sed 's/^- //; s/: .*//')
[[ -n $denied_argv ]] || fail "section 3 entries not found"

while IFS= read -r example; do
  if grep -Fxq -- "$example" <<<"$denied_argv"; then
    fail "section 2 offers '$example', which section 3 denies"
  fi
done <<<"${examples//, /$'\n'}"

# Section 2 names the current runner.
grep -Fq 'panepals execute-heredoc' <<<"$section2" || fail "section 2 does not name panepals execute-heredoc"
if grep -Fq 'tmux-a2a-postman' <<<"$lookup"; then
  fail "the lookup still names tmux-a2a-postman"
fi

# The hand-copied grep/rg summary and limits stay in step with the hook.
for phrase in \
  'grep, rg, ripgrep: allowed as a single command' \
  'exactly one &&' \
  'must not contain rm, sudo, curl or wget' \
  'Limits for every allowed command' \
  'Forms listed in section 3 are denied even with approval.' \
  'no ; or && chaining onto other commands except the grep/rg form above'; do
  grep -Fq -- "$phrase" <<<"$lookup" || fail "the lookup lacks: $phrase"
done

# Every term the summary says is rejected must appear in the hook's own check.
rg_body=$(sed -n '/^check_grep_rg_allow() {/,/^}/p' "$hook_source")
[[ -n $rg_body ]] || fail "check_grep_rg_allow not found in the hook"
# shellcheck disable=SC2016 # literal text to look for, not an expansion
for term in 'key' 'token' 'secret' 'credential' 'password' '.env' '.ssh' \
  'rm ' 'sudo ' 'curl ' 'wget ' '$(' '<(' '>('; do
  grep -Fq -- "$term" <<<"$rg_body" || fail "the hook's grep/rg check no longer mentions: $term"
done

printf 'ok - allowed-command lookup renders and agrees with the deny list and the hook\n'
