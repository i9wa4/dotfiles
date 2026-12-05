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
  '^tmux-a2a-postman([[:space:]]|$)'
  '^(cat|head|tail|wc|sort|uniq|cut)([[:space:]]|$)'
  # Deliberately broad: Git safety must come from the hook's parsed
  # effective-argv classifier, not raw regex substrings.
  '^git.*status([[:space:]]|$)'
  '^git.*diff([[:space:]]|$)'
  '^git.*log([[:space:]]|$)'
  '^git.*show([[:space:]]|$)'
)
declare -a DENY_PATTERNS=()
declare -a DENY_JUSTIFICATIONS=()
declare -a STRIP_DATA_ARGS=('__issue_373_unused_strip_arg__')
PATTERNS

run_hook() {
  local command="$1"

  jq -n --arg command "$command" \
    '{tool_input: {command: $command}}' |
    "$hook"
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
    if [[ $hint_tail != 'If this direct tmux-a2a-postman send-heredoc '* ]] ||
      [[ $hint_tail != *'help send-heredoc'* ]] || [[ $hint_tail == *'execute-heredoc'* ]]; then
      printf 'not ok - %s: direct-send denial must stay on the direct-send lane\n' "$name" >&2
      return 1
    fi
  elif [[ $reason != *$'\nRun the denied command through Postman. See tmux-a2a-postman help execute-heredoc.'* ]] ||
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
  example=$(sed -n '/^tmux-a2a-postman execute-heredoc /,/^POSTMAN_COMMAND$/p' <<<"$reason")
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
  'tmux-a2a-postman send-heredoc --to orchestrator <<EOF' \
  "one apostrophe '" \
  '$(whoami)' \
  'EOF'

# shellcheck disable=SC2016 # literal command substitution/backtick text for the hook to inspect
printf -v quoted_heredoc_with_literal_metacharacters '%s\n%s\n%s' \
  "tmux-a2a-postman send-heredoc --to orchestrator <<'EOF'" \
  'hello <node> $(literal) `literal`' \
  'EOF'

# shellcheck disable=SC2016 # literal command substitution text for the hook to inspect
printf -v two_unquoted_heredocs_with_odd_quote_before_substitution '%s\n%s\n%s\n%s\n%s' \
  'tmux-a2a-postman send-heredoc --to orchestrator <<FIRST <<SECOND' \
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
  "tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'A literal `code` word and $(literal)' \
  "$postman_delimiter"
assert_allowed 'generated quoted direct-send delimiter' "$generated_quoted_heredoc"

# shellcheck disable=SC2016 # literal substitution must remain unsafe when unquoted
printf -v generated_unquoted_heredoc '%s\n%s\n%s' \
  "tmux-a2a-postman send-heredoc --to m-REDACTED <<$postman_delimiter" \
  '$(whoami)' \
  "$postman_delimiter"
assert_denied 'generated unquoted delimiter still expands' "$generated_unquoted_heredoc" send

# Quoting the subcommand or using an absolute CLI path still invokes a direct
# send. Keep these independent of the plain-spelling assertion above.
# shellcheck disable=SC2016 # literal command substitution is unsafe fixture data
printf -v quoted_subcommand_unquoted '%s\n%s\n%s' \
  "tmux-a2a-postman 'send-heredoc' --to m-REDACTED <<$postman_delimiter" \
  '$(whoami)' \
  "$postman_delimiter"
# shellcheck disable=SC2016 # literal command substitution is unsafe fixture data
printf -v absolute_cli_unquoted '%s\n%s\n%s' \
  "/opt/postman/bin/tmux-a2a-postman send-heredoc --to m-REDACTED <<$postman_delimiter" \
  '$(whoami)' \
  "$postman_delimiter"
assert_denied 'quoted direct-send subcommand stays on send lane' "$quoted_subcommand_unquoted" send
assert_denied 'absolute CLI direct send stays on send lane' "$absolute_cli_unquoted" send

# A leading assignment is part of the same Bash simple command. Even with a
# safe quoted body, this spelling misses the current allow path and is denied.
printf -v assignment_direct_send '%s\n%s\n%s' \
  "FOO=bar tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
assert_denied 'assignment-prefixed direct send stays on send lane' "$assignment_direct_send" send
assert_denied 'assignment-prefixed ordinary command keeps execute hint' 'FOO=bar printf hello'

# These wrappers still invoke a direct send. Their quoted bodies are inert,
# but the current allow path denies each wrapped spelling.
printf -v command_direct_send '%s\n%s\n%s' \
  "command tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v command_dashdash_direct_send '%s\n%s\n%s' \
  "command -- tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v env_direct_send '%s\n%s\n%s' \
  "env NAME=value tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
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
  "command env NAME=value tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v command_dashdash_env_direct_send '%s\n%s\n%s' \
  "command -- env NAME=value tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
  'safe literal body' \
  "$postman_delimiter"
printf -v env_command_direct_send '%s\n%s\n%s' \
  "env NAME=value command tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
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
    "$option_prefix tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
    'safe literal body' \
    "$postman_delimiter"
  assert_denied "$option_prefix direct send stays on send lane" "$option_direct_send" send
  assert_denied "$option_prefix ordinary command keeps execute hint" \
    "$option_prefix printf hello"
done
assert_denied 'env option parsing stops after double dash' \
  "env -- -u NAME tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'"

# The denial walker unwraps these shell commands. Their direct send must keep
# the send-only hint even though the quoted heredoc body is inert. The hook
# receives synthetic command text; this fixture never invokes Postman.
printf -v shell_wrapped_quoted_send_script '%s\n%s\n%s' \
  "tmux-a2a-postman send-heredoc --to m-REDACTED <<'$postman_delimiter'" \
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
split_lf_unquoted="tmux-a2a-postman \\"$'\n'"send-heredoc --to m-REDACTED <<$postman_delimiter"$'\n''$(whoami)'$'\n'"$postman_delimiter"
# shellcheck disable=SC2016 # literal substitution is unsafe fixture data
split_crlf_unquoted="tmux-a2a-postman \\"$'\r\n'"send-heredoc --to m-REDACTED <<$postman_delimiter"$'\n''$(whoami)'$'\n'"$postman_delimiter"
assert_denied 'split LF direct-send generic denial stays on send lane' "$split_lf_unquoted" send
assert_denied 'split CRLF direct-send generic denial stays on send lane' "$split_crlf_unquoted" send

printf '%s\n' "DENY_PATTERNS=('^tmux-a2a-postman[[:space:]]+send-heredoc')" \
  "DENY_JUSTIFICATIONS=('synthetic direct-send pattern denial')" >>"$tmp_dir/deny-bash-patterns.sh"
assert_denied 'pattern-specific direct-send denial stays on send lane' "$generated_unquoted_heredoc" send
assert_denied 'split LF direct-send pattern denial stays on send lane' "$split_lf_unquoted" send
assert_denied 'split CRLF direct-send pattern denial stays on send lane' "$split_crlf_unquoted" send
# shellcheck disable=SC2016 # escaped opener quotes the delimiter in Bash
printf -v generated_escaped_heredoc '%s\n%s\n%s' \
  "tmux-a2a-postman send-heredoc --to m-REDACTED <<\\$postman_delimiter" \
  '$(literal)' \
  "$postman_delimiter"
assert_allowed 'generated escaped delimiter keeps body inert' "$generated_escaped_heredoc"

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
assert_allowed 'cat .envrc remains allowed' 'cat .envrc'
assert_allowed 'cat .env.example remains allowed' 'cat .env.example'

assert_real_git_success 'real fixture GIT-001 -C show shape' "git -C \"$git_fixture\" show HEAD:.env"
assert_real_git_success 'real fixture GIT-003 show --format path shape' 'git show --format=medium HEAD -- .env'
assert_real_git_success 'real fixture GIT-004 -- path shape' 'git show HEAD -- --stat .env'
assert_real_git_success 'real fixture GIT-006 --unified path shape' 'git log --unified=3 -- .env'
assert_real_git_success 'real fixture GIT-008 shell glob shape' 'git show HEAD:.e??'
assert_real_git_success 'real fixture GIT-008 git glob pathspec shape' 'git diff --name-only -- ":(glob).e*"'
assert_real_git_success 'real fixture GIT-009 .ssh colon rev:path shape' 'git show HEAD:.ssh:config'

printf 'ok - pretooluse-deny-bash heredoc and git secret-path regression checks passed\n'
