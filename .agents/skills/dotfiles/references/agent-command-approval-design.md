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
   literal. Use a quoted delimiter for message bodies. An unquoted
   heredoc with live expansions cannot pass automatic review.
2. The same Go process checks literal arguments against the shared Nix
   allowlist. A shell wrapper such as `bash -c` cannot inherit approval
   from its contents. Variables, arithmetic, Git configuration overrides
   and unlisted commands do not pass automatically. A silent success
   continues to client permissions.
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

Edit `nix/home-manager/agents/shared/bash-policy.nix` for the command list,
specific denial hints and Claude's native deny rules. Nix renders the same
policy and `allowed-bash-commands.txt` for both clients. Keep the PanePals
CLI available so the requester can reach the review channel.

Review argument constraints in `tools/go/shell-guard/policy.go` before
adding a command. An entry matches complete leading arguments and permits
additional arguments subject to those checks. Check file access, output
options and indirect execution. Do not grant a whole command family when
only one subcommand is needed.

Run `nix build '.#bash-hook-validators' --no-link`.
The Go tests cover syntax and argument decisions.
`bash-hook-validators` runs the wrapper against the generated policy and
checks missing, invalid and stalled policy reads. Neither check establishes
how installed clients handle a failure to start the wrapper.
