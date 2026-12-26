# Agent Hooks Architecture

Both clients use the Bash PreToolUse wrapper from `shared/bash-hook.nix`.
It runs the Go syntax guard before the existing Bash permission hook.
A successful parse continues to policy evaluation. The guard never grants
approval. See [Harness](agent-configuration.md) and
[Bash policy](deny-bash-design.md).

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
