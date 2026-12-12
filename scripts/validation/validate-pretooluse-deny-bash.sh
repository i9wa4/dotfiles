#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
hook_source="$repo_root/nix/home-manager/agents/scripts/pretooluse-deny-bash.sh"
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

hook="$tmp_dir/pretooluse-deny-bash.sh"
cp "$hook_source" "$hook"
chmod +x "$hook"

cat >"$tmp_dir/deny-bash-patterns.sh" <<'PATTERNS'
declare -a ALLOW_PATTERNS=(
  '^panepals([[:space:]]|$)'
  '^(cat|head|tail|wc|sort|uniq|cut)([[:space:]]|$)'
  # Deliberately broad: Git safety must come from the hook's parsed
  # effective-argv classifier, not raw regex substrings.
  '^git.*status([[:space:]]|$)'
  '^git.*diff([[:space:]]|$)'
  '^git.*log([[:space:]]|$)'
  '^git.*show([[:space:]]|$)'
  # Deliberately broad, like git: which backlog forms are allowed must come
  # from the hook's own subcommand check, not from this regex.
  '^backlog([[:space:]]|$)'
)
declare -a DENY_PATTERNS=()
declare -a DENY_JUSTIFICATIONS=()
declare -a STRIP_DATA_ARGS=('__issue_373_unused_strip_arg__')
PATTERNS

# Hook input is built first and passed as a here-string, not piped: a hook that
# exits without reading stdin would otherwise break the pipe under jq (SIGPIPE
# or "writing output failed"), which fails under pipefail depending on timing.
hook_input() {
  jq -n --arg command "$1" '{tool_input: {command: $command}}'
}

# The parameter lists of the grep/rg and git checks are not written out here:
# they are rendered from bash-commands-allowed.nix (allowParams), exactly as the
# generated patterns file carries them. Normally rendered with nix eval; inside
# nix flake check (no nix in the sandbox) RENDERED_DIR holds the same text,
# rendered beforehand (see nix/flake-parts/modules/bash-hook-validators.nix).
if [[ -n ${RENDERED_DIR:-} ]]; then
  params_fragment=$(cat "$RENDERED_DIR/params-fragment")
else
  params_fragment=$(
    nix eval --impure --raw --expr "
      let
        flake = builtins.getFlake \"$repo_root\";
        pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
        allowed = import $repo_root/nix/home-manager/agents/shared/bash-commands-allowed.nix { };
      in
      allowed.mkParamsFragment pkgs.lib.escapeShellArg
    "
  )
fi || {
  printf 'not ok - the allow parameter lists do not render\n' >&2
  exit 1
}
printf '%s\n' "$params_fragment" >>"$tmp_dir/deny-bash-patterns.sh"

run_hook() {
  local command="$1"
  local payload

  payload="$(hook_input "$command")"
  "$BASH" "$hook" <<<"$payload"
}

assert_denied() {
  local name="$1"
  local command="$2"
  local expected_hint="${3:-execute}"
  local output reason hint_tail

  output="$(run_hook "$command")"
  if ! jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1 <<<"$output"; then
    printf 'not ok - %s\nexpected deny JSON, got:\n%s\n' "$name" "${output:-<empty>}" >&2
    return 1
  fi
  reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$output")
  # The command is echoed in Fragment and may itself contain hint text.
  # The hook appends the actual diagnostic hint after that echo.
  hint_tail="${reason##*$'\n'}"
  if [ "$expected_hint" = send ]; then
    if [[ $hint_tail != 'If this direct panepals send-heredoc '* ]] ||
      [[ $hint_tail != *'help send-heredoc'* ]] || [[ $hint_tail == *'execute-heredoc'* ]]; then
      printf 'not ok - %s: direct-send denial must stay on the direct-send lane\n' "$name" >&2
      return 1
    fi
  elif [[ $reason != *$'\nRun the denied command through Postman. See panepals help execute-heredoc.'* ]] ||
    [[ $hint_tail != 'Replace pwd with the exact denied command' ]]; then
    printf 'not ok - %s: denial must describe the current execution lane\n' "$name" >&2
    return 1
  fi
}

assert_allowed() {
  local name="$1"
  local command="$2"
  local output

  output="$(run_hook "$command")"
  if [ -n "$output" ]; then
    printf 'not ok - %s\nexpected empty allow output, got:\n%s\n' "$name" "$output" >&2
    return 1
  fi
}

assert_executable_deny_hint() {
  local name="$1"
  local command="$2"
  local output reason example

  output="$(run_hook "$command")"
  if ! jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null <<<"$output"; then
    printf 'not ok - %s: expected deny JSON\n' "$name" >&2
    return 1
  fi
  reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$output")
  example=$(sed -n '/^panepals execute-heredoc /,/^POSTMAN_COMMAND$/p' <<<"$reason")
  if [ -z "$example" ] || [ "$(tail -n 1 <<<"$example")" != POSTMAN_COMMAND ] ||
    ! bash -n <<<"$example"; then
    printf 'not ok - %s: hint example is incomplete or invalid Bash\n' "$name" >&2
    return 1
  fi
  if [[ "$reason" != *$'\nPOSTMAN_COMMAND\nReplace pwd with the exact denied command' ]]; then
    printf 'not ok - %s: closing delimiter or suffix-absorbing prose is missing\n' "$name" >&2
    return 1
  fi
  if [[ "$reason. Command: $command" != *$'\nPOSTMAN_COMMAND\nReplace pwd with the exact denied command. Command: '* ]]; then
    printf 'not ok - %s: rendered command suffix reaches the delimiter\n' "$name" >&2
    return 1
  fi
}

# Fail closed when the hook cannot trust its patterns or tools (issue #619).
run_hook_in() {
  local dir="$1"
  local path_value="$2"
  local payload

  payload="$(hook_input 'cat README.md')"
  PATH="$path_value" "$BASH" "$dir/pretooluse-deny-bash.sh" <<<"$payload"
}

assert_fail_closed() {
  local name="$1"
  local dir="$2"
  local path_value="$3"
  local want_path="$4"
  local output

  output="$(run_hook_in "$dir" "$path_value")"
  if ! jq -e --arg needle "nix run '.#switch'" \
    '.hookSpecificOutput.permissionDecision == "deny"
      and (.hookSpecificOutput.permissionDecisionReason
        | contains($needle) and (contains("execute-heredoc") | not))' \
    >/dev/null 2>&1 <<<"$output"; then
    printf 'not ok - %s\nexpected fail-closed deny JSON, got:\n%s\n' "$name" "${output:-<empty>}" >&2
    return 1
  fi
  if [ "$want_path" = 1 ] && ! jq -e \
    '.hookSpecificOutput.permissionDecisionReason | contains("deny patterns unavailable at ")
      and contains("/deny-bash-patterns.sh;")' \
    >/dev/null 2>&1 <<<"$output"; then
    printf 'not ok - %s\nexpected the message to name the patterns path, got:\n%s\n' "$name" "$output" >&2
    return 1
  fi
}

make_hook_dir() {
  local dir="$tmp_dir/$1"

  mkdir "$dir"
  cp "$hook_source" "$dir/pretooluse-deny-bash.sh"
  chmod +x "$dir/pretooluse-deny-bash.sh"
  printf '%s' "$dir"
}

missing_dir="$(make_hook_dir patterns-missing)"
assert_fail_closed 'missing patterns file fails closed' "$missing_dir" "$PATH" 1

if [ "$(id -u)" -ne 0 ]; then
  unreadable_dir="$(make_hook_dir patterns-unreadable)"
  cp "$tmp_dir/deny-bash-patterns.sh" "$unreadable_dir/deny-bash-patterns.sh"
  chmod 000 "$unreadable_dir/deny-bash-patterns.sh"
  assert_fail_closed 'unreadable patterns file fails closed' "$unreadable_dir" "$PATH" 1
else
  printf 'skip - unreadable patterns case needs a non-root user\n'
fi

empty_dir="$(make_hook_dir patterns-empty)"
: >"$empty_dir/deny-bash-patterns.sh"
assert_fail_closed 'zero-byte patterns file fails closed' "$empty_dir" "$PATH" 1

broken_dir="$(make_hook_dir patterns-syntax-error)"
printf '%s\n' 'declare -a ALLOW_PATTERNS=(' "  '^cat([[:space:]]|\$)'" >"$broken_dir/deny-bash-patterns.sh"
assert_fail_closed 'syntax-error patterns file fails closed' "$broken_dir" "$PATH" 1

nojq_dir="$(make_hook_dir jq-missing)"
cp "$tmp_dir/deny-bash-patterns.sh" "$nojq_dir/deny-bash-patterns.sh"
nojq_bin="$tmp_dir/nojq-bin"
mkdir "$nojq_bin"
ln -s "$(command -v dirname)" "$nojq_bin/dirname"
if env PATH="$nojq_bin" "$BASH" -c 'command -v jq' >/dev/null 2>&1; then
  printf 'not ok - jq-missing fixture still finds jq\n' >&2
  exit 1
fi
assert_fail_closed 'jq missing fails closed' "$nojq_dir" "$nojq_bin" 0

# Failures that are not about the patterns file (guardian review of #619). The
# EXIT guard prints a static message; bash 3.2 can reach the path message first.
assert_static_deny() {
  local name="$1"
  local output="$2"

  if ! jq -e --arg needle "nix run '.#switch'" \
    '.hookSpecificOutput.permissionDecision == "deny"
      and (.hookSpecificOutput.permissionDecisionReason
        | contains($needle) and contains("failed unexpectedly") and (contains("execute-heredoc") | not))' \
    >/dev/null 2>&1 <<<"$output"; then
    printf 'not ok - %s\nexpected the static EXIT-guard deny JSON, got:\n%s\n' "$name" "${output:-<empty>}" >&2
    return 1
  fi
}

real_jq="$(command -v jq)"

# Patterns file whose first line fails: the subshell pre-validation passes under
# `if !` (errexit off) and the real source trips errexit, reaching the EXIT guard.
guard_dir="$(make_hook_dir patterns-false-first)"
printf '%s\n' 'false' 'ALLOW_PATTERNS=()' 'DENY_PATTERNS=()' >"$guard_dir/deny-bash-patterns.sh"
assert_fail_closed 'errexit inside the patterns file fails closed' "$guard_dir" "$PATH" 0
if [ "${BASH_VERSINFO[0]}" -ge 4 ]; then
  assert_static_deny 'errexit inside the patterns file reaches the EXIT guard' \
    "$(run_hook_in "$guard_dir" "$PATH")"
fi

# jq installed but broken: it exists on PATH, so `command -v jq` succeeds.
broken_jq_dir="$(make_hook_dir jq-broken)"
cp "$tmp_dir/deny-bash-patterns.sh" "$broken_jq_dir/deny-bash-patterns.sh"
broken_jq_bin="$tmp_dir/broken-jq-bin"
mkdir "$broken_jq_bin"
printf '#!/bin/sh\nexit 1\n' >"$broken_jq_bin/jq"
chmod +x "$broken_jq_bin/jq"
assert_static_deny 'broken jq fails closed' \
  "$(run_hook_in "$broken_jq_dir" "$broken_jq_bin:$PATH")"

# stdin that is not JSON: jq fails to parse it.
not_json_dir="$(make_hook_dir stdin-not-json)"
cp "$tmp_dir/deny-bash-patterns.sh" "$not_json_dir/deny-bash-patterns.sh"
assert_static_deny 'non-JSON stdin fails closed' \
  "$("$BASH" "$not_json_dir/pretooluse-deny-bash.sh" <<<'this is not json')"

# jq works for reading the command but fails when emitting a deny payload.
emit_dir="$(make_hook_dir emit-deny-fails)"
cp "$tmp_dir/deny-bash-patterns.sh" "$emit_dir/deny-bash-patterns.sh"
emit_bin="$tmp_dir/emit-fails-bin"
mkdir "$emit_bin"
printf '#!/bin/sh\ncase " $* " in *" -n "*) exit 1 ;; esac\nexec "%s" "$@"\n' "$real_jq" >"$emit_bin/jq"
chmod +x "$emit_bin/jq"
emit_payload="$(hook_input 'cat .env')"
assert_static_deny 'failing jq in emit_deny_payload fails closed' \
  "$(PATH="$emit_bin:$PATH" "$BASH" "$emit_dir/pretooluse-deny-bash.sh" <<<"$emit_payload")"

# Failed command substitutions inside conditions must not read as "no secret"
# (issue #624): with tr failing, secret-path and git-alias checks used to see an
# empty string and allow.
tr_dir="$(make_hook_dir tr-fails)"
cp "$tmp_dir/deny-bash-patterns.sh" "$tr_dir/deny-bash-patterns.sh"
tr_bin="$tmp_dir/tr-fails-bin"
mkdir "$tr_bin"
printf '#!/bin/sh\nexit 1\n' >"$tr_bin/tr"
chmod +x "$tr_bin/tr"
for c in 'cat .env' 'cat ~/.ssh/id_rsa' 'git show HEAD:.env' 'git -c alias.x=show x HEAD:README.md' 'cat README.md'; do
  tr_payload="$(hook_input "$c")"
  assert_static_deny "failing tr fails closed: $c" \
    "$(PATH="$tr_bin:$PATH" "$BASH" "$tr_dir/pretooluse-deny-bash.sh" <<<"$tr_payload")"
done

# unwrap_shell_wrapper must fail, not return an empty script with success, when a
# substitution inside it fails (issue #624). Unit test: load the three functions
# from the hook and make trim_bash_fragment fail.
unwrap_functions="$(sed -n \
  -e '/^trim_bash_fragment() {$/,/^}$/p' \
  -e '/^strip_one_quote_layer() {$/,/^}$/p' \
  -e '/^unwrap_shell_wrapper() {$/,/^}$/p' "$hook_source")"
unwrap_ok="$(
  eval "$unwrap_functions"
  unwrap_shell_wrapper "bash -c 'echo hi'"
)"
if [ "$unwrap_ok" != "echo hi" ]; then
  printf 'not ok - unwrap_shell_wrapper positive control, got: %s\n' "$unwrap_ok" >&2
  exit 1
fi
# shellcheck disable=SC2329 # replaces trim_bash_fragment inside the unit test
unwrap_status="$(
  eval "$unwrap_functions"
  trim_bash_fragment() { return 1; }
  if unwrap_shell_wrapper "bash -c 'rm -rf x'" >/dev/null; then
    echo unwrapped-with-success
  else
    echo failed
  fi
)"
if [ "$unwrap_status" != "failed" ]; then
  printf 'not ok - unwrap_shell_wrapper must fail when a substitution fails, got: %s\n' "$unwrap_status" >&2
  exit 1
fi

assert_denied 'unlisted command stays denied with patterns present' 'rm -rf /tmp/issue-619-unused'

git_fixture="$tmp_dir/git-fixture"
mkdir "$git_fixture"
git -C "$git_fixture" init -q
git -C "$git_fixture" config user.email "fixture@example.invalid"
git -C "$git_fixture" config user.name "fixture"
mkdir -p "$git_fixture/secrets" "$git_fixture/.ssh" "$git_fixture/config/zsh"
printf 'placeholder\n' >"$git_fixture/.env"
printf 'placeholder\n' >"$git_fixture/.env.example"
printf 'placeholder\n' >"$git_fixture/.example"
printf 'placeholder\n' >"$git_fixture/.e??"
printf 'placeholder\n' >"$git_fixture/--stat"
printf 'placeholder\n' >"$git_fixture/.ssh:config"
printf 'placeholder\n' >"$git_fixture/.ssh/config"
printf 'placeholder\n' >"$git_fixture/.ssh/id_rsa"
printf 'placeholder\n' >"$git_fixture/secrets/api.key"
printf 'placeholder\n' >"$git_fixture/config/zsh/keybind.zsh"
git -C "$git_fixture" add -Af -- .
git -C "$git_fixture" commit -qm 'fixture'

assert_real_git_success() {
  local name="$1"
  local command="$2"

  if ! bash -lc "cd \"$git_fixture\" && $command >/dev/null"; then
    printf 'not ok - %s\nreal git fixture command failed: %s\n' "$name" "$command" >&2
    return 1
  fi
}

# shellcheck disable=SC2016 # literal command substitution text for the hook to inspect
printf -v unquoted_heredoc_with_odd_quote_before_substitution '%s\n%s\n%s\n%s' \
  'panepals send-heredoc --to coordinator <<EOF' \
  "one apostrophe '" \
  '$(whoami)' \
  'EOF'

# shellcheck disable=SC2016 # literal command substitution/backtick text for the hook to inspect
printf -v quoted_heredoc_with_literal_metacharacters '%s\n%s\n%s' \
  "panepals send-heredoc --to coordinator <<'EOF'" \
  'hello <node> $(literal) `literal`' \
  'EOF'

# shellcheck disable=SC2016 # literal command substitution text for the hook to inspect
printf -v two_unquoted_heredocs_with_odd_quote_before_substitution '%s\n%s\n%s\n%s\n%s' \
  'panepals send-heredoc --to coordinator <<FIRST <<SECOND' \
  "one apostrophe '" \
  'FIRST' \
  '$(whoami)' \
  'SECOND'

assert_denied \
  'unquoted heredoc command substitution after literal apostrophe' \
  "$unquoted_heredoc_with_odd_quote_before_substitution" send

assert_denied \
  'two unquoted heredocs keep body quote state isolated' \
  "$two_unquoted_heredocs_with_odd_quote_before_substitution" send

assert_allowed \
  'quoted heredoc body keeps literal metacharacters inert' \
  "$quoted_heredoc_with_literal_metacharacters"

# Postman reply guidance uses message IDs containing both '-' and '.' in its
# quoted delimiter. Keep the body synthetic so this test never sends mail.
postman_delimiter='POSTMAN_BODY_m-20261202T164428.660213000Z-5cqOCu'
# shellcheck disable=SC2016 # literal substitutions are data inside the fixture
printf -v generated_quoted_heredoc '%s\n%s\n%s' \
  "panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'A literal `code` word and $(literal)' \
  "$postman_delimiter"
assert_allowed 'generated quoted direct-send delimiter' "$generated_quoted_heredoc"

# shellcheck disable=SC2016 # literal substitution must remain unsafe when unquoted
printf -v generated_unquoted_heredoc '%s\n%s\n%s' \
  "panepals send-heredoc --to m-REDACTED <<$postman_delimiter" \
  '$(whoami)' \
  "$postman_delimiter"
assert_denied 'generated unquoted delimiter still expands' "$generated_unquoted_heredoc" send

# Quoting the subcommand or using an absolute CLI path still invokes a direct
# send. Keep these independent of the plain-spelling assertion above.
# shellcheck disable=SC2016 # literal command substitution is unsafe fixture data
printf -v quoted_subcommand_unquoted '%s\n%s\n%s' \
  "panepals 'send-heredoc' --to m-REDACTED <<$postman_delimiter" \
  '$(whoami)' \
  "$postman_delimiter"
# shellcheck disable=SC2016 # literal command substitution is unsafe fixture data
printf -v absolute_cli_unquoted '%s\n%s\n%s' \
  "/opt/postman/bin/panepals send-heredoc --to m-REDACTED <<$postman_delimiter" \
  '$(whoami)' \
  "$postman_delimiter"
assert_denied 'quoted direct-send subcommand stays on send lane' "$quoted_subcommand_unquoted" send
assert_denied 'absolute CLI direct send stays on send lane' "$absolute_cli_unquoted" send

# A leading assignment is part of the same Bash simple command. Even with a
# safe quoted body, this spelling misses the current allow path and is denied.
printf -v assignment_direct_send '%s\n%s\n%s' \
  "FOO=bar panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
assert_denied 'assignment-prefixed direct send stays on send lane' "$assignment_direct_send" send
assert_denied 'assignment-prefixed ordinary command keeps execute hint' 'FOO=bar printf hello'

# These wrappers still invoke a direct send. Their quoted bodies are inert,
# but the current allow path denies each wrapped spelling.
printf -v command_direct_send '%s\n%s\n%s' \
  "command panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v command_dashdash_direct_send '%s\n%s\n%s' \
  "command -- panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v env_direct_send '%s\n%s\n%s' \
  "env NAME=value panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
assert_denied 'command-wrapped direct send stays on send lane' "$command_direct_send" send
assert_denied 'command -- direct send stays on send lane' "$command_dashdash_direct_send" send
assert_denied 'env assignment direct send stays on send lane' "$env_direct_send" send
assert_denied 'command-wrapped ordinary command keeps execute hint' 'command printf hello'
assert_denied 'env-wrapped ordinary command keeps execute hint' 'env NAME=value printf hello'

# A second supported wrapper still reaches the same direct send. Each fixture
# checks the appended hint rather than text echoed from its Fragment.
printf -v command_env_direct_send '%s\n%s\n%s' \
  "command env NAME=value panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v command_dashdash_env_direct_send '%s\n%s\n%s' \
  "command -- env NAME=value panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v env_command_direct_send '%s\n%s\n%s' \
  "env NAME=value command panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
assert_denied 'command env direct send stays on send lane' "$command_env_direct_send" send
assert_denied 'command -- env direct send stays on send lane' "$command_dashdash_env_direct_send" send
assert_denied 'env command direct send stays on send lane' "$env_command_direct_send" send
assert_denied 'nested ordinary command keeps execute hint' 'command env NAME=value printf hello'

# Option-bearing wrappers are denied by policy but still execute the direct
# send they wrap. Assert the appended diagnostic for inert, quoted bodies;
# these strings are passed only to the hook and never invoke Postman.
for option_prefix in 'command -p' 'env -i PATH=/usr/bin' 'env -u NAME' \
  'env -uNAME' 'command -p env -i PATH=/usr/bin'; do
  printf -v option_direct_send '%s\n%s\n%s' \
    "$option_prefix panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
    'safe literal body' \
    "$postman_delimiter"
  assert_denied "$option_prefix direct send stays on send lane" "$option_direct_send" send
  assert_denied "$option_prefix ordinary command keeps execute hint" \
    "$option_prefix printf hello"
done
assert_denied 'env option parsing stops after double dash' \
  "env -- -u NAME panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'"

# The denial walker unwraps these shell commands. Their direct send must keep
# the send-only hint even though the quoted heredoc body is inert. The hook
# receives synthetic command text; this fixture never invokes Postman.
printf -v shell_wrapped_quoted_send_script '%s\n%s\n%s' \
  "panepals send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
for shell_name in bash sh zsh; do
  for shell_flag in c lc cl; do
    wrapped_send="$shell_name -$shell_flag \"$shell_wrapped_quoted_send_script\""
    assert_denied "$shell_name -$shell_flag direct send stays on send lane" "$wrapped_send" send
    assert_denied "$shell_name -$shell_flag ordinary command keeps execute hint" \
      "$shell_name -$shell_flag 'printf hello'"
  done
done
wrapped_option_send="bash -c \"env -i PATH=/usr/bin $shell_wrapped_quoted_send_script\""
assert_denied 'shell and env option wrappers compose on send lane' "$wrapped_option_send" send
for outer_prefix in 'env NAME=value' 'env -i PATH=/usr/bin' 'env -u NAME' \
  'command -p env NAME=value'; do
  composed_send="$outer_prefix bash -c \"$shell_wrapped_quoted_send_script\""
  assert_denied "$outer_prefix and shell direct send stays on send lane" "$composed_send" send
  assert_denied "$outer_prefix and shell ordinary command keeps execute hint" \
    "$outer_prefix bash -c 'printf hello'"
done

# A Bash line continuation between the CLI and subcommand must not change
# the diagnostic lane. The raw prefix does not match either split command.
# shellcheck disable=SC2016 # literal substitution is unsafe fixture data
split_lf_unquoted="panepals \\"$'\n'"send-heredoc --to m-REDACTED <<$postman_delimiter"$'\n''$(whoami)'$'\n'"$postman_delimiter"
# shellcheck disable=SC2016 # literal substitution is unsafe fixture data
split_crlf_unquoted="panepals \\"$'\r\n'"send-heredoc --to m-REDACTED <<$postman_delimiter"$'\n''$(whoami)'$'\n'"$postman_delimiter"
assert_denied 'split LF direct-send generic denial stays on send lane' "$split_lf_unquoted" send
assert_denied 'split CRLF direct-send generic denial stays on send lane' "$split_crlf_unquoted" send

printf '%s\n' "DENY_PATTERNS=('^panepals[[:space:]]+send-heredoc')" \
  "DENY_JUSTIFICATIONS=('synthetic direct-send pattern denial')" >>"$tmp_dir/deny-bash-patterns.sh"
assert_denied 'pattern-specific direct-send denial stays on send lane' "$generated_unquoted_heredoc" send
assert_denied 'split LF direct-send pattern denial stays on send lane' "$split_lf_unquoted" send
assert_denied 'split CRLF direct-send pattern denial stays on send lane' "$split_crlf_unquoted" send
# shellcheck disable=SC2016 # escaped opener quotes the delimiter in Bash
printf -v generated_escaped_heredoc '%s\n%s\n%s' \
  "panepals send-heredoc --to m-REDACTED <<\\$postman_delimiter" \
  '$(literal)' \
  "$postman_delimiter"
assert_allowed 'generated escaped delimiter keeps body inert' "$generated_escaped_heredoc"

heredoc_variant_index=0
for heredoc_variant in \
  $'cat <<\'A+B\'\nbody\nA+B' \
  $'cat <<A+B\nbody\nA+B' \
  $'cat <<\\A+B\nbody\nA+B' \
  $'cat <<\'AB\'C\nbody\nABC' \
  $'cat <<\'AB\nbody\nAB' \
  $'cat <<"A B"\nbody\nA B' \
  $'cat <<\nbody' \
  $'cat <<$X\nbody\n$X' \
  $'cat <<-\'A+B\'\nbody\nA+B' \
  $'cat <<A\'B\'\nbody\nAB'; do
  heredoc_variant_index=$((heredoc_variant_index + 1))
  assert_denied "heredoc delimiter variant denied: $heredoc_variant_index" "$heredoc_variant"
done

heredoc_variant_index=0
for heredoc_variant in \
  $'cat <<\'EOF\'\nbody\nEOF' \
  $'cat <<EOF\nbody\nEOF' \
  $'cat <<\\EOF\nbody\nEOF' \
  $'cat <<-EOF\n\tbody\n\tEOF' \
  $'cat <<\'E.F-G_1\'\nbody\nE.F-G_1' \
  $'cat <<EOF | head -n 1\nbody\nEOF' \
  $'cat <<\'EOF\' | head -n 1\nbody\nEOF'; do
  heredoc_variant_index=$((heredoc_variant_index + 1))
  assert_allowed "heredoc delimiter variant allowed: $heredoc_variant_index" "$heredoc_variant"
done

heredoc_variant_index=0
for heredoc_punct in '+' ',' ':' '=' '@' '%' '/' '~' '^' '!' '*' '?' '#' '$' '{' '}' '[' ']'; do
  for heredoc_form in "'A${heredoc_punct}B'" "A${heredoc_punct}B" "\\A${heredoc_punct}B" "\"A${heredoc_punct}B\""; do
    heredoc_variant_index=$((heredoc_variant_index + 1))
    printf -v heredoc_variant '%s\n%s\n%s\n%s' \
      "cat <<${heredoc_form}" 'body' "A${heredoc_punct}B" 'cat .env'
    assert_denied "heredoc delimiter variant with trailing command: $heredoc_variant_index" "$heredoc_variant"
  done
done

for heredoc_form in "'EOF'" 'EOF' '\EOF'; do
  heredoc_variant_index=$((heredoc_variant_index + 1))
  printf -v heredoc_variant '%s\n%s\n%s\n%s' \
    "cat <<${heredoc_form}" 'body' 'EOF' 'cat .env'
  assert_denied "heredoc delimiter variant with trailing command: $heredoc_variant_index" "$heredoc_variant"
done

# shellcheck disable=SC2016 # synthetic command text, not expanded here
assert_denied 'heredoc delimiter variant: shift expression' 'echo $((1<<2))'

shift_dir="$(make_hook_dir shift-forms)"
cat >"$shift_dir/deny-bash-patterns.sh" <<'PATTERNS'
declare -a ALLOW_PATTERNS=(
  '^(echo|cat|a|declare)([[:space:]]|\[|$)'
  '^\(\('
  '^\[[[:space:]]'
  '^:([[:space:]]|$)'
)
declare -a DENY_PATTERNS=()
declare -a DENY_JUSTIFICATIONS=()
declare -a STRIP_DATA_ARGS=('__unused__')
PATTERNS
printf '%s\n' "$params_fragment" >>"$shift_dir/deny-bash-patterns.sh"

assert_denied_in() {
  local name="$1"
  local dir="$2"
  local command="$3"
  local output payload

  payload="$(hook_input "$command")"
  output="$("$BASH" "$dir/pretooluse-deny-bash.sh" <<<"$payload")"
  if ! jq -e '.hookSpecificOutput.permissionDecision == "deny"' >/dev/null 2>&1 <<<"$output"; then
    printf 'not ok - %s\nexpected deny JSON, got:\n%s\n' "$name" "${output:-<empty>}" >&2
    return 1
  fi
}

assert_allowed_in() {
  local name="$1"
  local dir="$2"
  local command="$3"
  local output payload

  payload="$(hook_input "$command")"
  output="$("$BASH" "$dir/pretooluse-deny-bash.sh" <<<"$payload")"
  if [ -n "$output" ]; then
    printf 'not ok - %s\nexpected empty allow output, got:\n%s\n' "$name" "$output" >&2
    return 1
  fi
}

heredoc_variant_index=0
for heredoc_variant in \
  $'(( y = 1 <<\'2\' ))\ncat .env\n2' \
  $'((y=1<<\'2\'))\ncat .env\n2' \
  $'((y=1<<2))\ncat .env\n2' \
  $'(( y = 1 <<"2" ))\ncat .env\n2' \
  $'echo $((1<<\'2\'))\ncat .env\n2' \
  $'echo $[1<<\'2\' ]\ncat .env\n2' \
  $'echo $[1<<2]\ncat .env\n2' \
  $'a[1 <<\'2\' ]=x\ncat .env\n2' \
  $'declare a[1 <<\'2\' ]=x\ncat .env\n2' \
  $'echo ${x/<<\'2\' /y}\ncat .env\n2' \
  $'echo ${x/<<2/y}\ncat .env\n2' \
  $'(( y = 1 +\n1 <<\'2\' ))\ncat .env\n2' \
  $'echo "a\n<<\'2\' "\ncat .env\n2' \
  $'echo \'a\n<<\'2\' \'\ncat .env\n2' \
  $'echo ${x/\n<<\'2\' /y}\ncat .env\n2' \
  $': # "\necho "a\n<<\'2\'\n"; cat .env\n2' \
  $'echo $\'a\\\' <<\'2\'\n\'; cat .env\n2' \
  $'echo $\'a\\\'\n<<\'2\' \'\ncat .env\n2' \
  $'echo hi # "\necho "a\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo hi # \'\necho \'a\ncat <<\'2\'\n\'; rm marker2\n2' \
  $': # \'\necho \'a\ncat <<\'2\'\n\'; rm marker2\n2' \
  $'echo \\ #"\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo \\ #\'\ncat <<\'2\'\n\'; rm marker2\n2' \
  $'echo a\\;#"\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo \\\\\\ #"\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo \\\t#"\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo \\\t#\'\ncat <<\'2\'\n\'; rm marker2\n2' \
  $'echo "a"\\ #"\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo \\ \\ #"\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo hi\t# "\necho "a\ncat <<\'2\'\n"; rm marker2\n2' \
  $'echo hi\t# \'\necho \'a\ncat <<\'2\'\n\'; rm marker2\n2'; do
  heredoc_variant_index=$((heredoc_variant_index + 1))
  assert_denied_in "heredoc delimiter variant with trailing command: shift $heredoc_variant_index" "$shift_dir" "$heredoc_variant"
done

heredoc_variant_index=0
for heredoc_variant in \
  $'[ x <<\'EOF\' ]\nbody\nEOF' \
  $'(( x++ )); cat <<\'EOF\'\nbody\nEOF' \
  $'echo ${x}; cat <<\'EOF\'\nbody\nEOF' \
  $'a[1]=x; cat <<\'EOF\'\nbody\nEOF' \
  $'echo "line1\nline2"' \
  $'echo \'line1\nline2\'' \
  $'echo "line1\nline2" "line3\nline4"' \
  $'echo "first line\n\nsecond paragraph"' \
  $': # it\'s fine\necho ok' \
  $': # "\ncat <<\'EOF\'\nbody\nEOF' \
  $'echo a#"b"\ncat <<\'EOF\'\nbody\nEOF' \
  $'echo a#\'b\'\ncat <<\'EOF\'\nbody\nEOF' \
  $'echo a\\\n #"\ncat <<\'EOF\'\nbody\nEOF' \
  $'echo a#"b\necho "c\ncat <<\'2\'\n"; rm marker2\n2'; do
  heredoc_variant_index=$((heredoc_variant_index + 1))
  assert_allowed_in "heredoc delimiter variant allowed in context: $heredoc_variant_index" "$shift_dir" "$heredoc_variant"
done

assert_executable_deny_hint 'rg pipeline denial hint' 'rg --files help | head -n 2'
assert_executable_deny_hint 'gh gist denial hint' 'gh gist view 00000000000000000000000000000000 --raw'

protected_paths=(
  id_rsa
  id_ed25519
  /etc/shadow
  .netrc
  .pgpass
  .npmrc
  server.pem
  .kube/config
)

for secret_path in "${protected_paths[@]}"; do
  assert_denied "git show rev:path: $secret_path" "git show HEAD:$secret_path"
  assert_denied "quoted git show rev:path: $secret_path" "git show \"HEAD:$secret_path\""
  assert_denied "single-quoted git show rev:path: $secret_path" "git show 'HEAD:$secret_path'"
done

assert_denied 'G406-F1 git show rev:path .env' 'git show HEAD:.env'
assert_denied 'G406-F1 git show rev:path secret key' 'git show HEAD:secrets/api.key'
assert_denied 'G406-F1 git show quote-concatenated rev:path' 'git show HEAD:".env"'
assert_denied 'G406-F1 git show with global option' 'git --no-pager show HEAD:.env'
assert_denied 'GIT-001 git show with global -C' "git -C \"$git_fixture\" show HEAD:.env"
assert_denied 'GIT-001 git log with global -C' "git -C \"$git_fixture\" log -p -- .env"
assert_denied 'GIT-001 git diff with global -C' "git -C \"$git_fixture\" diff HEAD~1 -- .env"
assert_denied 'GIT-001 unsupported global option is rejected before raw allow' 'git --literal-pathspecs show HEAD:.env'
assert_denied 'GIT-002 command-local show alias is rejected' 'git -c alias.x=show x HEAD:.env'
assert_denied 'GIT-002 command-local log alias is rejected' 'git -c alias.x=log x -p -- .env'
assert_denied 'G406-F2 git show commit path defaults to patch' 'git show HEAD -- .env'
assert_denied 'G406-F2 git show explicit patch path' 'git show --patch HEAD -- .env'
assert_denied 'G406-F2 git show short patch path' 'git show -p HEAD -- secrets/api.key'
assert_denied 'GIT-003 git show --format does not suppress patch' 'git show --format=medium HEAD -- .env'
assert_allowed 'GIT-003 git show -s --format suppresses patch' 'git show -s --format=medium HEAD -- .env'
assert_denied 'GIT-004 git show treats --stat after -- as pathspec' 'git show HEAD -- --stat .env'
assert_denied 'GIT-004 git show treats --name-only after -- as pathspec' 'git show HEAD -- --name-only .env'
assert_denied 'GIT-005 git show rejects ANSI-C dollar quote' "git show HEAD:$'.env'"
assert_denied 'GIT-005 git show rejects concatenated ANSI-C dollar quote' "git show HEAD:prefix$'.env'"
assert_denied 'G406-F3 git log short patch path' 'git log -p -- .env'
assert_denied 'G406-F3 git log unified patch path' 'git log -u -- secrets/api.key'
assert_denied 'G406-F3 git log long patch path' 'git log --patch -- secrets/api.key'
assert_denied 'G406-F3 git log patch-count path' 'git log --patch=1 -- .env'
assert_denied 'G406-F3 git log patch-with-stat path' 'git log --patch-with-stat -- .env'
assert_denied 'GIT-006 git log -U path' 'git log -U3 -- .env'
assert_denied 'GIT-006 git log --unified path' 'git log --unified -- .env'
assert_denied 'GIT-006 git log --unified=count path' 'git log --unified=3 -- .env'
assert_denied 'GIT-007 git log patch bare protected operand' 'git log -p secrets'
assert_denied 'G406-F4 git diff path after boundary' 'git diff -- secrets/api.key'
assert_denied 'G406-F4 git diff relative protected path' 'git diff HEAD -- .ssh/id_rsa'
assert_denied 'G406-F4 git diff pathspec magic literal' 'git diff -- :(literal).env'
assert_denied 'G406-F4 git diff multiple paths one protected' 'git diff -- README.md secrets/api.key'
assert_denied 'GIT-007 git diff bare protected operand' 'git diff secrets'
assert_denied 'GIT-008 git show shell glob rev:path' 'git show HEAD:.e??'
assert_denied 'GIT-008 git diff shell brace path' 'git diff -- .{env,example}'
assert_denied 'GIT-008 git diff nonliteral git glob pathspec' 'git diff -- :(glob).e*'
assert_denied 'GIT-009 git show .ssh colon rev:path' 'git show HEAD:.ssh:config'
assert_allowed 'GIT-010 git diff name-only secret path remains metadata-only' 'git diff --name-only -- .env'
assert_allowed 'GIT-010 git diff name-status secret path remains metadata-only' 'git diff --name-status -- .env'
assert_allowed 'GIT-010 git diff stat secret path remains metadata-only' 'git diff --stat -- .env'
assert_allowed 'GIT-010 git diff shortstat secret path remains metadata-only' 'git diff --shortstat -- .env'
assert_allowed 'GIT-010 git diff numstat secret path remains metadata-only' 'git diff --numstat -- .env'
assert_allowed 'GIT-010 git diff summary secret path remains metadata-only' 'git diff --summary -- .env'
assert_allowed 'GIT-010 git diff raw secret path remains metadata-only' 'git diff --raw -- .env'
assert_allowed 'GIT-010 git diff quiet secret path remains metadata-only' 'git diff --quiet -- .env'
assert_denied 'GIT-010 git diff patch precedence over name-only' 'git diff --name-only -p -- .env'

assert_allowed 'git status remains allowed' 'git status'
assert_allowed 'git show metadata stat remains allowed' 'git show --stat HEAD'
assert_allowed 'git show metadata stat with secret path remains allowed' 'git show --stat HEAD -- .env'
assert_allowed 'git show non-secret rev:path remains allowed' 'git show HEAD:config/zsh/keybind.zsh'
assert_allowed 'git log metadata-only secret path remains allowed' 'git log -- .env'
assert_allowed 'git log patch non-secret path remains allowed' 'git log -p -- config/zsh/keybind.zsh'
assert_allowed 'git diff non-secret path remains allowed' 'git diff -- config/zsh/keybind.zsh'
assert_allowed 'cat non-secret keybind remains allowed' 'cat config/zsh/keybind.zsh'

# Decision cases from the old-vs-new comparison that moved the grep/rg and git
# parameters into data: the grep/rg check matches secret words as bare
# substrings, the other checks match whole words. Both stay as they were.
assert_denied 'grep bare-substring secret word (keybind) stays denied' 'grep keybind src'
assert_denied 'grep bare-substring secret word (tokenizer) stays denied' 'grep -rn tokenizer src'
assert_denied 'grep upper-case secret word stays denied' 'grep KEY src'
assert_denied 'grep .env.local stays denied' 'grep foo .env.local'
assert_denied 'cd path then grep with a secret word stays denied' 'cd /tmp && grep token src'
assert_denied 'grep rejected word (rm) stays denied' 'grep -rn rm src'
assert_denied 'grep newline-chained command stays denied' $'grep foo x\nls'
assert_denied 'grep with two && stays denied' 'cd /a && cd /b && grep foo x'
assert_allowed 'grep plain pattern stays allowed' 'grep -n foo file.txt'
assert_allowed 'cd path then grep stays allowed' 'cd /tmp && grep -rn foo src'
assert_allowed 'grep .envrc stays allowed' 'grep foo .envrc'
assert_allowed 'grep .env.example stays allowed' 'grep foo .env.example'
assert_denied 'cat plural secret word stays denied' 'cat tokens.txt'
assert_allowed 'cat token_bucket identifier stays allowed' 'cat src/token_bucket.py'
assert_denied 'cat id_ed25519 stays denied' 'cat ~/.ssh/id_ed25519'
assert_denied 'cat .kube/config stays denied' 'cat ~/.kube/config'
assert_denied 'cat /etc/shadow stays denied' 'cat /etc/shadow'
assert_denied 'git alias config before status stays denied' 'git -c alias.x=status status'
assert_denied 'git joined -c alias stays denied' 'git -calias.x=status status'
assert_denied 'git unknown global option stays denied' 'git --foo status'
assert_denied 'git glob character in a path stays denied' 'git diff -- "a*b"'
assert_denied 'git non-literal pathspec magic stays denied' 'git diff -- ":(glob)a"'
assert_allowed 'git literal pathspec magic stays allowed' 'git diff -- ":(literal)a.txt"'
assert_allowed 'git global flag before status stays allowed' 'git --no-pager status'
assert_allowed 'git -C path before log stays allowed' 'git -C /tmp log --oneline'
assert_allowed 'git joined --git-dir option stays allowed' 'git --git-dir=.git status'
assert_denied 'git push stays denied' 'git push'

# A patterns file without the parameter lists leaves the grep/rg and git checks
# without data: the hook denies instead of guessing, like a missing file.
params_missing_dir="$(make_hook_dir params-missing)"
printf '%s\n' 'declare -a ALLOW_PATTERNS=()' 'declare -a DENY_PATTERNS=()' >"$params_missing_dir/deny-bash-patterns.sh"
assert_fail_closed 'patterns file without the parameter lists fails closed' "$params_missing_dir" "$PATH" 1
params_empty_dir="$(make_hook_dir params-empty)"
{
  printf '%s\n' 'declare -a ALLOW_PATTERNS=()' 'declare -a DENY_PATTERNS=()'
  sed '/^GIT_SUBCOMMANDS=(/,/^)/d' <<<"$params_fragment"
  printf '%s\n' 'GIT_SUBCOMMANDS=()'
} >"$params_empty_dir/deny-bash-patterns.sh"
assert_fail_closed 'patterns file with an empty parameter list fails closed' "$params_empty_dir" "$PATH" 1
assert_allowed 'cat .envrc remains allowed' 'cat .envrc'
assert_allowed 'cat .env.example remains allowed' 'cat .env.example'

# sort/uniq/cut option vetting (issue #621): writes and program execution are
# denied, including abbreviated long options; normal read-only forms stay allowed.
for c in \
  'sort -o out in' 'sort -oout in' 'sort -uo out in' 'sort -u -o out in' \
  'sort --output=out in' 'sort --output out in' 'sort --out=out in' 'sort --outp out in' 'sort --o=out in' \
  'sort --compress-program=sh in' 'sort --compress-program sh in' 'sort --comp=sh in' 'sort --co=sh in' \
  'sort -T /tmp in' 'sort -T/tmp in' 'sort --temporary-directory=/tmp in' 'sort --temp=/tmp in' 'sort --t=/tmp in' \
  'uniq in out' 'uniq -c in out' 'uniq -f 1 in out' 'uniq -f1 in out'; do
  assert_denied "#621 denies: $c" "$c"
done
for c in \
  'sort -u' 'sort -r file' 'sort -t, -k2 file' 'sort -n -k 2,2 file' 'sort -k1,1 -S 10M file' \
  'sort --reverse file' 'sort --check file' 'sort --unique file' 'sort --files0-from=list' \
  'sort -- -o' \
  'uniq -c' 'uniq -d file' 'uniq -f 1 file' 'uniq -f1 file' \
  'cut -d, -f1' 'cut -d, -f1 file' \
  'cat file | sort | uniq -c' 'cat file | sort -u | cut -d, -f1'; do
  assert_allowed "#621 allows: $c" "$c"
done

# Guardian review of #621: value-taking options without `=`, shell expansion,
# quote forms and command-name shapes.
# shellcheck disable=SC2016 # literal expansion text for the hook to inspect
for c in \
  'sort --random-source -- -o out in' 'sort --random -- -o out in' 'sort --ra -- -o out in' \
  'sort --files0-from -- -o out in' 'sort --key -- -o out in' 'sort --field-separator -- -o out in' \
  'sort --buffer-size -- -o out in' 'sort --batch-size -- -o out in' 'sort --parallel -- -o out in' \
  'sort --sort -- -o out in' 'sort -t -- -o out in' 'sort -k -- -o out in' 'sort -S -- -o out in' \
  'sort --rev file' \
  'uniq --skip-fields -- in out' 'uniq -f -- in out' \
  'sort {-o,out} in' 'sort ${HOME:+-o} out in' 'sort ${X--o}out in' \
  'uniq {in,out}' 'uniq in${IFS}out' 'uniq *.txt' 'sort ~/file' 'sort file?' 'sort file[12]' \
  $'sort \'-o\' x in' 'sort -\o x in' $'sort --o\'\'ut=x in' \
  '/usr/bin/sort -o x y' 'env sort -o x y'; do
  assert_denied "#621 review denies: $c" "$c"
done
for c in \
  'sort --check=quiet file' 'sort --field-separator=, file' 'sort --sort=numeric file' 'sort --stable file'; do
  assert_allowed "#621 review allows: $c" "$c"
done

# backlog (Backlog.md board CLI) is allowed as an allow-list of exact paths:
# task list/view/create/edit, search, board and board view. Everything else
# keeps the prompt, including backlog alone and any word that selects --watch.
# The patterns copy above has a broad `^backlog` regex, so only the hook's own
# check can decide these.
for c in \
  'backlog task list' 'backlog task list --json' 'backlog task list --plain --limit 5' \
  'backlog task create "watch the build"' 'backlog task list --plain' 'backlog task list -s "To Do" --plain' \
  'backlog task view 12' 'backlog task view 12 --plain' \
  'backlog search "rotate the API key" --plain' 'backlog search foo' \
  'backlog board' 'backlog board view' 'backlog board view --vertical' \
  'backlog "task" list' "backlog 'task' view 3" 'backlog t\ask list'; do
  assert_allowed "backlog read or board output allowed: $c" "$c"
done
for c in \
  'backlog task create "Fix login" -d "details" -l bug --plain' \
  'backlog task create "Compare a > b ; c | d"' 'backlog task create "rotate the API key"' \
  'backlog task edit 12 -s Done' 'backlog task edit 12 --notes "ok" --plain'; do
  assert_allowed "backlog task write allowed: $c" "$c"
done
assert_allowed 'backlog newline inside quotes is data' "backlog task create \"line one"$'\n'"line two\""
assert_allowed 'backlog pipeline into allowed readers' 'backlog task list --plain | head -20'
assert_allowed 'backlog search into sort and uniq' 'backlog search foo --plain | sort | uniq -c'

# Every group that keeps the prompt, with and without its options.
for c in \
  'backlog task' 'backlog task archive 12' 'backlog task delete 12' 'backlog task restore 12' \
  'backlog task demote 12' 'backlog task complete 12' 'backlog tasks list' 'backlog tasks create x' \
  'backlog draft' 'backlog draft list' 'backlog draft create "Idea"' 'backlog draft edit 3' \
  'backlog draft archive 3' 'backlog draft promote 3' 'backlog draft view 3' \
  'backlog milestone list' 'backlog milestone add "v1"' 'backlog milestones list' \
  'backlog doc list' 'backlog doc create "Notes"' \
  'backlog decision list' 'backlog decision create "Use X"' \
  'backlog board export' 'backlog board export board.md --force' \
  'backlog board --vertical' 'backlog board --vertical export' 'backlog board -m export' \
  'backlog board --layout vertical view' \
  'backlog browser' 'backlog browser --host 0.0.0.0' 'backlog browser --no-open -p 7000' \
  'backlog browser export out' 'backlog browser export out --tasks' \
  'backlog mcp start' 'backlog mcp start --cwd /tmp' 'backlog mcp' \
  'backlog init' 'backlog init proj --defaults' \
  'backlog agents' 'backlog agents --update-instructions' \
  'backlog completion install' 'backlog completion install --shell zsh' \
  'backlog completion __complete "backlog t" 9' \
  'backlog config' 'backlog config get defaultStatus' 'backlog config list' \
  'backlog config set defaultEditor vim' 'backlog config set autoCommit true' \
  'backlog doctor' 'backlog doctor --fix --yes' 'backlog cleanup' \
  'backlog instructions' 'backlog overview' \
  'backlog --version' 'backlog -v' 'backlog --help' 'backlog -h' 'backlog --plain' \
  'backlog help browser' 'backlog unknown-subcommand' 'backlog ' 'backlog   '; do
  assert_denied "backlog prompt kept: $c" "$c"
done
assert_denied 'backlog alone keeps the prompt' 'backlog'

# An option that keeps the command running keeps the prompt on every allowed
# path: bare, as --option=value, quoted, in any position, after `--`.
for c in \
  'backlog task list --json --watch' 'backlog task list --watch --json' \
  'backlog task list --watch=true --json' 'backlog task list --json --watch=1' \
  'backlog task list --watch=' 'backlog task list "--watch" --json' \
  "backlog task list '--watch' --json" 'backlog task list --json -- --watch' \
  'backlog task list --json "--wat"ch' 'backlog task list --json --w\atch' \
  'backlog task view 1 --watch' 'backlog task create x --watch' 'backlog task edit 1 --watch' \
  'backlog search foo --watch' 'backlog board view --watch' 'backlog task list --plain -s Done --watch'; do
  assert_denied "backlog watch option keeps the prompt: $c" "$c"
done

# The agents' environment points backlog at the shared board, so anything that
# would move the target keeps the prompt: a --cwd option anywhere (bare, as
# --cwd=value, quoted, escaped, after `--`) and any prefix that sets the
# environment or the directory before the command.
for c in \
  'backlog task list --cwd /tmp' 'backlog task list --cwd=/tmp' 'backlog task list --plain --cwd /tmp' \
  'backlog task list --cwd' 'backlog task view 1 --cwd /tmp' 'backlog task create x --cwd /tmp' \
  'backlog task edit 1 --cwd=/tmp -s Done' 'backlog search foo --cwd /tmp' \
  'backlog board view --cwd /tmp' 'backlog task list "--cwd" /tmp' "backlog task list '--cwd=/tmp'" \
  'backlog task list --c\wd /tmp' 'backlog task list "--c"wd=/tmp' 'backlog task list -- --cwd /tmp' \
  'backlog --cwd /tmp task list' 'backlog task --cwd /tmp list'; do
  assert_denied "backlog --cwd keeps the prompt: $c" "$c"
done
for c in \
  'BACKLOG_CWD=/tmp backlog task list' 'BACKLOG_CWD=/tmp backlog board' 'BACKLOG_CWD= backlog task list' \
  'PANEPALS_BACKLOG_ROOT=/tmp backlog task list' 'PANEPALS_BACKLOG_ROOT=/tmp backlog board view' \
  'FOO=1 BACKLOG_CWD=/tmp backlog task list' \
  'env BACKLOG_CWD=/tmp backlog task list' 'env PANEPALS_BACKLOG_ROOT=/tmp backlog task list' \
  'env -i BACKLOG_CWD=/tmp backlog task list' 'env -u BACKLOG_CWD backlog task list' \
  'export BACKLOG_CWD=/tmp && backlog task list' 'export BACKLOG_CWD=/tmp; backlog task list' \
  'export PANEPALS_BACKLOG_ROOT=/tmp && backlog task list' 'declare -x BACKLOG_CWD=/tmp && backlog task list' \
  'BACKLOG_CWD=/tmp; backlog task list' 'cd /tmp && backlog task list' '(cd /tmp; backlog task list)' \
  'bash -c "BACKLOG_CWD=/tmp backlog task list"' "sh -c 'export BACKLOG_CWD=/tmp; backlog task list'" \
  'command backlog task list' 'time backlog task list' 'nohup backlog task list'; do
  assert_denied "backlog environment prefix keeps the prompt: $c" "$c"
done

# Argument order: an option before the subcommand, a different case, or an
# extra word before the action cannot reach a subcommand that keeps the prompt.
for c in \
  'backlog --cwd /tmp browser' 'backlog --plain browser' 'backlog --host x browser' \
  'backlog --cwd /tmp task list' 'backlog --plain task list' 'backlog --plain search foo' \
  'backlog -- browser' 'backlog -- task list' 'backlog --version task list' 'backlog -h browser' \
  'backlog -v task list' 'backlog --version --help' \
  'backlog task --plain list' 'backlog task --cwd /tmp list' 'backlog task -- list' \
  'backlog config --plain set autoCommit true' 'backlog board --plain export' \
  'backlog BROWSER' 'backlog Browser' 'backlog Task list' 'backlog TASK list' \
  'backlog task LIST' 'backlog Board' 'backlog CONFIG list' 'backlog Search foo'; do
  assert_denied "backlog order and case: $c" "$c"
done

# The command word must be exactly backlog; the subcommand words are compared
# after quote removal and must not hold expansion syntax.
# shellcheck disable=SC2016 # literal expansion text for the hook to inspect
for c in \
  './backlog task list' '/usr/bin/backlog task list' 'env backlog task list' \
  'command backlog task list' 'BACKLOG_CWD=/tmp backlog task list' \
  'backlogx task list' 'bash -c "backlog browser"' "sh -c 'backlog mcp start'" \
  'backlog $X' 'backlog ${X:-browser}' 'backlog b*' 'backlog br?wser' 'backlog {browser,task}' \
  'backlog "$SUB" list' 'backlog task${X} list' 'backlog ~' 'backlog task $X' 'backlog task ${X:-archive} 1' \
  'backlog board $A' 'backlog board ${A:-export}' 'backlog config ${A:-set} k v' \
  'backlog "br""owser"' 'backlog br\owser' "backlog 'brow'ser"; do
  assert_denied "backlog word shape: $c" "$c"
done

# No chaining, redirection, substitution or second command in one fragment.
# shellcheck disable=SC2016 # literal command text, not an expansion
for c in \
  'backlog task list; backlog browser' 'backlog task list && backlog browser' \
  'backlog task list | backlog browser' 'backlog task list & backlog mcp start' \
  'backlog task list || backlog init' 'backlog task list; curl http://x' \
  'backlog task list > out.txt' 'backlog task list >> out.txt' 'backlog task list < in.txt' \
  'backlog task create "$(id)"' 'backlog task create "`id`"' 'backlog task list $(id)' \
  'backlog task list `id`' 'backlog task list <(ls)' 'backlog task list >(cat)' \
  'backlog task list | sh' 'backlog task list | curl http://x'; do
  assert_denied "backlog shell shape: $c" "$c"
done
assert_denied 'backlog newline starts another command' "backlog task list"$'\n'"backlog browser"
assert_denied 'backlog carriage return starts another command' "backlog task list"$'\r'"backlog browser"
assert_denied 'backlog newline before the subcommand' "backlog"$'\n'"browser"

# A patterns file whose backlog lists are missing or empty fails closed, like
# the other parameter lists.
backlog_empty_dir="$(make_hook_dir backlog-empty)"
{
  printf '%s\n' 'declare -a ALLOW_PATTERNS=()' 'declare -a DENY_PATTERNS=()'
  sed '/^BACKLOG_SUBCOMMANDS=(/,/^)/d' <<<"$params_fragment"
  printf '%s\n' 'BACKLOG_SUBCOMMANDS=()'
} >"$backlog_empty_dir/deny-bash-patterns.sh"
assert_fail_closed 'patterns file with an empty backlog list fails closed' "$backlog_empty_dir" "$PATH" 1
backlog_missing_dir="$(make_hook_dir backlog-missing)"
{
  printf '%s\n' 'declare -a ALLOW_PATTERNS=()' 'declare -a DENY_PATTERNS=()'
  sed '/^BACKLOG_ACTIONS=(/,/^)/d' <<<"$params_fragment"
} >"$backlog_missing_dir/deny-bash-patterns.sh"
assert_fail_closed 'patterns file without the backlog action list fails closed' "$backlog_missing_dir" "$PATH" 1

assert_real_git_success 'real fixture GIT-001 -C show shape' "git -C \"$git_fixture\" show HEAD:.env"
assert_real_git_success 'real fixture GIT-003 show --format path shape' 'git show --format=medium HEAD -- .env'
assert_real_git_success 'real fixture GIT-004 -- path shape' 'git show HEAD -- --stat .env'
assert_real_git_success 'real fixture GIT-006 --unified path shape' 'git log --unified=3 -- .env'
assert_real_git_success 'real fixture GIT-008 shell glob shape' 'git show HEAD:.e??'
assert_real_git_success 'real fixture GIT-008 git glob pathspec shape' 'git diff --name-only -- ":(glob).e*"'
assert_real_git_success 'real fixture GIT-009 .ssh colon rev:path shape' 'git show HEAD:.ssh:config'

# A generated ALLOWED_SUMMARY line is shown in the execution-lane denial,
# before the lookup pointer, and the pinned last line stays last.
summary_dir="$(make_hook_dir summary-line)"
{
  cat "$tmp_dir/deny-bash-patterns.sh"
  printf '%s\n' "ALLOWED_SUMMARY='Allowed without approval: aa, bb (read-only)'"
} >"$summary_dir/deny-bash-patterns.sh"
summary_payload="$(hook_input 'curl http://x')"
summary_out="$("$BASH" "$summary_dir/pretooluse-deny-bash.sh" <<<"$summary_payload")"
summary_reason=$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$summary_out")
if [[ $(jq -r '.hookSpecificOutput.permissionDecision' <<<"$summary_out") != deny ]] ||
  [[ $summary_reason != *$'\nAllowed without approval: aa, bb (read-only)\nTo see what runs without approval, cat '* ]] ||
  [[ ${summary_reason##*$'\n'} != 'Replace pwd with the exact denied command' ]]; then
  printf 'not ok - denial message lists the generated allowed commands\n%s\n' "$summary_reason" >&2
  exit 1
fi
summary_send_payload="$(hook_input 'panepals send-heredoc --to x <<EOF
body
EOF')"
if ! summary_send="$("$BASH" "$summary_dir/pretooluse-deny-bash.sh" <<<"$summary_send_payload")" ||
  [[ $summary_send == *'Allowed without approval'* ]]; then
  printf 'not ok - the direct-send lane must not carry the allowed-commands line\n' >&2
  exit 1
fi

printf 'ok - pretooluse-deny-bash heredoc and git secret-path regression checks passed\n'
