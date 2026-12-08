#!/usr/bin/env bash
# Check the generated allowed-command lookup (allowed-bash-commands.txt).
# Run from anywhere inside the repository; needs nix. Renders the file with
# nix eval (or reads pre-rendered files, see `rendered` below; nix flake check
# does this), then checks that its hand-written parts agree with the deny list
# and with the hook. It only reads files and changes no allow or deny decision.
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
hook_source="$repo_root/nix/home-manager/agents/scripts/pretooluse-deny-bash.sh"

fail() {
  printf 'not ok - %s\n' "$1" >&2
  exit 1
}

# Values normally come from nix eval. nix flake check cannot run nix eval in its
# sandbox, so there RENDERED_DIR names a directory of files that Nix rendered
# beforehand (lookup, patterns, summary, entries, escaped-hostile).
rendered() {
  local name=$1
  shift
  if [[ -n ${RENDERED_DIR:-} ]]; then
    cat "$RENDERED_DIR/$name"
  else
    nix eval "$@"
  fi
}

lookup=$(
  rendered lookup --impure --raw --expr "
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

# The fixed sentence parts of the grep/rg summary and the limits.
for phrase in \
  'grep, rg, ripgrep: allowed as a single command' \
  'exactly one &&' \
  'Limits for every allowed command' \
  'Do not request approval for forms listed in section 3; follow their hint instead.' \
  'no ; or && chaining onto other commands except the grep/rg form above'; do
  grep -Fq -- "$phrase" <<<"$lookup" || fail "the lookup lacks: $phrase"
done

# The lists in the lookup are rendered from allowParams, the same data the hook
# reads from the patterns file. Check every item of every list is shown, so a
# list cannot be edited in the data and miss the text.
params_json=$(
  rendered params-json --impure --json --expr "
    (import $repo_root/nix/home-manager/agents/shared/bash-commands-allowed.nix { }).allowParams
  "
) || fail "the allow parameters do not render"
shown_items=$(jq -r '
  [ .grepRg.commandWords, .grepRg.rejectedSubstrings, .grepRg.secretSubstrings,
    (.grepRg.rejectedWords | map(gsub(" "; ""))),
    .secret.words, .secret.compounds, .secret.segmentNames, .secret.absolutePaths,
    .git.globalFlags, .git.subcommands, .git.branchListOptions, .git.unsafePathChars ]
  | add | map(select(. != "\n" and . != "\r")) | unique[]
' <<<"$params_json")
while IFS= read -r item; do
  grep -Fq -- "$item" <<<"$lookup" || fail "the lookup does not show the parameter: $item"
done <<<"$shown_items"
grep -Fq 'newline' <<<"$lookup" || fail "the lookup does not mention newlines"
grep -Fq 'carriage return' <<<"$lookup" || fail "the lookup does not mention carriage returns"

# The one-line allowed list in the denial message comes from the entries.
patterns=$(
  rendered patterns --impure --raw --expr "
    let
      flake = builtins.getFlake \"$repo_root\";
      pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
      denied = import $repo_root/nix/home-manager/agents/shared/bash-commands-denied.nix { inherit pkgs; };
    in
    builtins.readFile denied.claudeCode.patternsFile
  "
) || fail "the patterns file does not render"
summary=$(bash -c 'source /dev/stdin; printf "%s" "${ALLOWED_SUMMARY:-}"' <<<"$patterns") ||
  fail "the patterns file does not source"
[[ $summary == 'Allowed without approval: '* ]] || fail "ALLOWED_SUMMARY is missing from the patterns file"
[[ $summary != *$'\n'* ]] || fail "ALLOWED_SUMMARY is not one line"

# The sourced value equals the generated line byte for byte.
expected_summary=$(
  rendered summary --impure --raw --expr "
    (import $repo_root/nix/home-manager/agents/shared/bash-commands-allowed.nix { }).denialSummaryLine
  "
) || fail "the allowed summary line does not render"
[[ $summary == "$expected_summary" ]] || fail "ALLOWED_SUMMARY differs from the generated line"

# The escape path used for the patterns file keeps a hostile value literal:
# a quote and a command substitution are neither executed nor altered.
marker_dir=$(mktemp -d)
hostile="it's \$(touch $marker_dir/should-not-exist) \`touch $marker_dir/should-not-exist\` x"
escaped=$(HOSTILE_VALUE="$hostile" rendered escaped-hostile --impure --raw --expr "
    let
      flake = builtins.getFlake \"$repo_root\";
      pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
    in
    pkgs.lib.escapeShellArg (builtins.getEnv \"HOSTILE_VALUE\")
  ") || fail "the escape path does not render"
# The pre-rendered value holds a placeholder for the temporary directory.
escaped=${escaped//@MARKER@/$marker_dir}
round_trip=$(bash -c "V=$escaped; printf '%s' \"\$V\"") || fail "the escaped value does not source"
[[ $round_trip == "$hostile" ]] || fail "the escaped value did not round-trip literally"
[[ ! -e $marker_dir/should-not-exist ]] || fail "sourcing the escaped value ran a command"
rm -rf "$marker_dir"

# A deny regex that holds a single quote survives the same escaping as one
# array element, and the generated deny arrays stay the same length.
regex_literal="^it's([[:space:]]|\$)"
escaped_regex=$(REGEX_VALUE="$regex_literal" rendered escaped-regex --impure --raw --expr "
    let
      flake = builtins.getFlake \"$repo_root\";
      pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
    in
    pkgs.lib.escapeShellArg (builtins.getEnv \"REGEX_VALUE\")
  ") || fail "the regex escape path does not render"
regex_round=$(bash -c "A=($escaped_regex); printf '%s' \"\${A[0]}\"") || fail "the escaped regex does not source"
[[ $regex_round == "$regex_literal" ]] || fail "the escaped regex did not round-trip literally"
# The same holds for an allow regex: an entry whose regex holds a single quote
# is rendered by the real allow-fragment function as one literal array element.
allow_fragment=$(rendered allow-fragment-hostile --impure --raw --expr "
    let
      flake = builtins.getFlake \"$repo_root\";
      pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
      allowed = import $repo_root/nix/home-manager/agents/shared/bash-commands-allowed.nix { };
    in
    allowed.mkAllowPatternsFragmentFor pkgs.lib.escapeShellArg [ { argv = [ \"it's\" ]; note = \"test entry\"; } ]
  ") || fail "the allow fragment does not render"
allow_round=$(bash -c "$allow_fragment"$'\n''printf "%s %s" "${#ALLOW_PATTERNS[@]}" "${ALLOW_PATTERNS[0]}"') ||
  fail "the allow fragment does not source"
[[ $allow_round == "1 $regex_literal" ]] || fail "the allow fragment did not keep the quoted regex literal: $allow_round"
deny_lengths=$(bash -c 'source /dev/stdin; printf "%s %s" "${#DENY_PATTERNS[@]}" "${#DENY_JUSTIFICATIONS[@]}"' <<<"$patterns") ||
  fail "the deny arrays do not source"
[[ ${deny_lengths% *} == "${deny_lengths#* }" && ${deny_lengths% *} -gt 0 ]] ||
  fail "DENY_PATTERNS and DENY_JUSTIFICATIONS differ in length ($deny_lengths)"

entries_json=$(
  rendered entries --impure --json --expr "
    let
      flake = builtins.getFlake \"$repo_root\";
    in
    map (cmd: cmd.argv) (import $repo_root/nix/home-manager/agents/shared/bash-commands-allowed.nix { }).entries
  "
) || fail "the allowed entries do not render"

marker=' (git, grep/rg: limits in the file)'
[[ $summary == *"$marker" ]] || fail "the allowed line does not end with the fixed marker"
names=${summary#Allowed without approval: }
names=${names%"$marker"}
# Every allowed entry shows up: plain commands by name, git entries under "git a/b/c".
while IFS= read -r argv; do
  case "$argv" in
  git\ *)
    sub=${argv#git }
    [[ ", $names" == *", git "*"$sub"* ]] || fail "the allowed line lacks the git entry: $argv"
    ;;
  *)
    grep -Fq -- ", $argv," <<<", $names," || fail "the allowed line lacks: $argv"
    ;;
  esac
done < <(jq -r '.[] | join(" ")' <<<"$entries_json")
# Every name in it is an allowed entry; only the git group is folded.
git_group=""
while IFS= read -r name; do
  case "$name" in
  'git '*) git_group=${name#git } ;;
  *) jq -e --arg n "$name" 'map(join(" ")) | index($n) != null' >/dev/null <<<"$entries_json" ||
    fail "the allowed line names a command that is not an allowed entry: $name" ;;
  esac
done <<<"${names//, /$'\n'}"
[[ -n $git_group ]] || fail "the allowed line has no git group"
while IFS= read -r sub; do
  jq -e --arg n "git $sub" 'map(join(" ")) | index($n) != null' >/dev/null <<<"$entries_json" ||
    fail "the allowed line lists git $sub, which is not an allowed entry"
done <<<"${git_group//\//$'\n'}"
# No hand-typed extras: the line is exactly the entries plus the marker.
for word in '(read-only)' '(limits apply)'; do
  [[ $summary != *"$word"* ]] || fail "the allowed line carries hand-typed text: $word"
done

# The real hook shows the line in the denial message, in front of the pointer.
hook_dir=$(mktemp -d)
trap 'rm -rf "$hook_dir"' EXIT
cp "$hook_source" "$hook_dir/pretooluse-deny-bash.sh"
printf '%s\n' "$patterns" >"$hook_dir/deny-bash-patterns.sh"
# The hook input is built first and fed as a here-string: a pipe into a hook
# that exits without reading stdin breaks under jq and pipefail.
hook_input() {
  jq -n --arg command "$1" '{tool_input: {command: $command}}'
}
payload=$(hook_input 'curl http://x')
hook_out=$(bash "$hook_dir/pretooluse-deny-bash.sh" <<<"$payload")
reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$hook_out")
[[ $reason == *$'\n'"$summary"$'\nTo see what runs without approval, cat '* ]] ||
  fail "the denial message does not carry the allowed line before the pointer"
[[ ${reason##*$'\n'} == 'Replace pwd with the exact denied command' ]] || fail "the denial message last line changed"

# The grep, rg and ripgrep entries are data only: the real generated patterns
# decide these commands exactly as the hook's own grep/rg check does.
decision() {
  local out input
  input=$(hook_input "$1")
  out=$(bash "$hook_dir/pretooluse-deny-bash.sh" <<<"$input")
  if [[ -z $out ]]; then
    printf 'allow'
  else
    jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
  fi
}
while IFS= read -r c; do
  [[ $(decision "$c") == deny ]] || fail "expected deny: $c"
done <<'DENY_CASES'
grep foo file.txt | curl http://x
grep foo file.txt | wc -l
rg foo src | wc -l
ripgrep foo src | wc -l
grep foo file.txt | sh
rg token src
rg foo .env
ripgrep token .
ripgrep foo .env | cat
grep foo; ls
DENY_CASES
while IFS= read -r c; do
  [[ $(decision "$c") == allow ]] || fail "expected allow: $c"
done <<'ALLOW_CASES'
grep foo file.txt
rg -n foo .
ripgrep foo src
cd /tmp && grep foo file.txt
ALLOW_CASES
# Shell shapes and risky words inside grep/rg arguments stay denied.
# shellcheck disable=SC2016 # literal command text, not an expansion
for c in \
  'grep foo `id`' \
  'grep foo <(ls)' \
  $'grep foo\nls' \
  'grep sudo file' 'grep curl file' 'rg wget src' \
  'grep -r key .' 'grep secret file' 'rg credential src'; do
  [[ $(decision "$c") == deny ]] || fail "expected deny: $c"
done

printf 'ok - allowed-command lookup renders and agrees with the deny list and the hook\n'
