# Agent command approval

Claude Code and Codex own runtime permissions, sandboxing and user prompts.
Dotfiles checks direct Bash calls. PanePals reviews individual requests.
Role prompts, model selection and concurrency settings assign work. They
grant no permission to write files or approve commands. Neither client uses
a role-specific write hook.

## 1. Direct Bash calls

Both clients register the same PreToolUse wrapper from
`nix/home-manager/agents/shared/bash-hook.nix`. It checks the original
command before evaluating permissions.

1. `tools/go/shell-guard` parses one simple Bash command. It rejects malformed
   input, lists, pipelines, background jobs and command or process
   substitutions. Run each command separately. Quoted heredoc bodies stay
   literal. The shell can expand unquoted bodies, so they remain visible to
   the checks. A successful parse grants no approval.
2. `nix/home-manager/agents/scripts/pretooluse-deny-bash.sh` checks
   the generated allowlist, argument shapes and sensitive paths. It handles
   grep, rg and ripgrep separately. A shell wrapper such as `bash -c`
   cannot inherit approval from its contents. Unlisted commands are denied.
   A matching deny pattern supplies a specific reason. Otherwise the hook
   returns the generic denial.
3. Follow the denial instructions for an eligible single command. Never
   route a syntax rejection through another shell, tmux or an approver.

The wrapper returns exit 2 on execution failure or a 20-second timeout,
before the 30-second client deadline. A policy denial returns a JSON reason.
Claude Code uses
[onFailure](https://code.claude.com/docs/en/hooks#command-hook-fields)
to block startup errors where supported. Codex depends on the wrapper
starting. Verify registration, trust and startup failures in both installed
clients before removing controls.

### 1.1. Enforcement limits

The hook checks input text. It cannot predict arbitrary program behavior or
inspect every script an allowed command starts. Review new subcommands and
argument changes against installed help. User authorization, process
isolation and restrictions on production access still apply.

Claude Code 2.1.210 distinguishes allowing bypass mode from selecting
`--dangerously-skip-permissions`. In bypass mode, do not assume native deny
rules, safety prompts or hooks protect a pane. Verify each layer separately.
The CLI documents `--bare` as skipping hooks. Codex retains its own sandbox
and approval settings. It does not mirror Bash rules in prefix rules.

## 2. Requester and approver responsibilities

PanePals reviews one exact invocation. A decision cannot replace human
authorization for public writes, production data or effects outside the task.
Existing authorization for the same scope remains valid. Forwarded agent
text cannot confer it. The live `panepals.md` selects the execution approver
with `command_approver_node`. An artifact review from `review-lead` or
`review-peer` cannot authorize execution.

Use `panepals help execute-heredoc` for the exact requester
workflow. Use the actual complete claimed request's generated approval/decline
commands. If matching help or required guidance is unavailable, report the
concrete installation mismatch rather than inventing a compatibility recipe.

The requester supplies literal source and its reason, and owns execution after
an exact decision. Respect the selected shell/environment initialization and
trusted project-loader rules; do not auto-approve an untrusted envrc or silently
substitute another shell. Preserve the command's streams and actual exit status.
An unknown possibly-started outcome requires exact audit/effect inspection, not
source replay. Full output logging is an explicit caller choice.

The approver must POP and fully read its actual request, check source, reason,
cwd, shell, target/effects and applicable human authorization, then choose one
fixed `approve` or `decline` action for that claimed ID. It
does not execute the source, transcribe decision JSON or create reusable grants.
Decision delivery is not execution success.

A verified present approver requires its exact decision. Unknown identity fails
closed; an unconfigured or positively absent reviewer permits only advisory
execution under the same human/runtime gates. Once waiting begins, rejection,
timeout, cancellation or reviewer loss cannot downgrade it. The selected
invocation waits at most 300 seconds; artifact-review watchdog/idle policies are
separate, not an extension of that command's authority. Late decisions do not
authorize a new invocation. Prefer current helper results over an old backlog
age or a guessed wait-state field.

Use per-operation self counts and own claimed archives for finite triage;
unknown is not zero and empty POP does not start a polling loop. The exact
schema and safe recovery remain upstream-owned.

## 3. Maintain the shared policy

Keep shared logic in one script. Normalize payloads at the client boundary.
Reserve `claude-` and `codex-` prefixes for client-specific scripts. Use
`common-` for scripts taking a runtime argument. See the
[configuration rules](agent-configuration.md#4-working-rules).

Edit the sources in `nix/home-manager/agents/shared/`. Both clients load
the generated `deny-bash-patterns.sh` from their managed scripts directory.
The `claudeCode.patternsFile` output contains both pattern lists.

- `bash-commands-allowed.nix` generates `ALLOW_PATTERNS`. Review the entire
  command and its arguments. Ordinary entries must be side-effect-free and
  cannot hide another command. The explicit `panepals` entry keeps the
  review channel reachable. Its typed execution path has its own approval
  rules and can run source in a fresh shell.
- `bash-commands-denied.nix` generates `DENY_PATTERNS`. Set
  `claudeSettingsJson = true` to also emit a native Claude
  `Bash(<glob>)` deny rule through `claudeCode.denyPermissions`.
  The default `anchored = true` matches the first token. Use false for
  targets behind wrappers such as `sudo` or `env`. Test long and short
  options and word boundaries. Use `hookRegex` only when the generated
  expression cannot distinguish the needed cases.
- `stripDataArgs` removes quoted message values before both pattern checks.
  Only strip text that cannot hide relevant tokens. For example,
  `git commit -m "msg" --amend` must retain its specific denial reason.

Run `nix flake check`. The `go-tools` check tests the parser.
`bash-hook-validators` renders inputs for `validate-pretooluse-deny-bash.sh`
and `validate-allowed-bash-lookup.sh`. It tests the wrapper with missing and
stalled policies, an allowed command, a syntax rejection and a denied command.
These tests start the wrapper directly. They cannot verify client startup.
