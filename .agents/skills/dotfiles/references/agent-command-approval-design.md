# Agent Command Approval Design

Dotfiles owns local authority and runtime policy. Matching installed PanePals
help and shipped Skills own exact mail/approval syntax, fields and recovery.
The old execute-bash flags, reusable thread/grant policy and hand-written
APPROVED decisions are retired.

## 1. Separate authorities

Runtime permissions and sandboxing belong to Claude Code and Codex. The shared
Bash hook uses `nix/home-manager/agents/shared/bash-commands-allowed.nix` for
automatic admission and `bash-commands-denied.nix` for specific denial messages
and Claude native deny entries; `pretooluse-deny-bash.sh` and
[deny rationale](deny-bash-design.md) explain the distinction. This reference
does not expand hooks or make PanePals an OS enforcement boundary.

PanePals reviews one exact invocation. A decision does not replace required
human permission for public writes, production data or out-of-scope effects.
Existing explicit authorization for the current action/scope remains valid;
wrapping a command does not itself require another confirmation or exempt it
from a gate. Forwarding agent text never creates human authority.

The live graph and roles in `panepals.md` select who executes, who decides
command review, and who reviews artifacts. Builders execute; the designated
`command_approver_node` decides typed execution requests; `review-lead` and
`review-peer` review artifacts. Ordinary `APPROVED:` review prose is not an
execution decision.

## 2. Requester and approver responsibilities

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
fixed `approve-execution` or `decline-execution` action for that claimed ID. It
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
