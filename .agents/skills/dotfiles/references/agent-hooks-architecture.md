# Agent Hooks Architecture

Both clients use the Bash PreToolUse wrapper from `shared/bash-hook.nix`.
It runs the Go syntax guard before the existing Bash permission hook.
A successful parse grants no approval. The wrapper limits the combined
check to 20 seconds and returns exit 2 on failure or timeout, before
the 30-second client limit. A policy denial still returns its JSON reason.

CI checks the wrapper with a missing or stalled policy and with actual
allow, syntax rejection and denial cases. Claude Code also uses
[onFailure](https://code.claude.com/docs/en/hooks#command-hook-fields)
to block hook startup errors on versions that support it. Codex relies
on the wrapper starting. Verify registration, trust and failure behavior
in both running clients before removing existing controls.
See [Harness](agent-configuration.md) and [Bash policy](deny-bash-design.md).

## 1. Role boundaries

PanePals supplies the role policy. Codex role prompts, model selection
and concurrency settings describe work assignments. They grant no
permission to write files or approve commands. Neither client uses a
role-specific write hook.

## 2. Adding a hook

Use [the shared configuration rules](agent-configuration.md#4-working-rules).
Keep common event handling in one script. If payloads differ, normalize
them at the client boundary and document the difference. Reserve
`claude-` and `codex-` prefixes for client-specific implementations.
A script with no prefix serves both clients. Use `common-` when the
caller passes a runtime argument.
