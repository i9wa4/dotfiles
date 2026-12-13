# Agent Hooks Architecture

This document describes how Claude Code and Codex CLI register lifecycle
hooks and helper scripts in this repo, and where the two runtimes are
already aligned versus where they still drift. It is descriptive — it
records the current state after the 2026-04-29 hook reduction — and
prescriptive about the direction we want to keep pulling in.

It complements `.agents/skills/dotfiles/references/agent-config-philosophy.md`
(high-level principles) and
`.agents/skills/dotfiles/references/deny-bash-design.md` (the deny rule data
model). Read those first for the "why share at all" rationale; this doc is the
"where we are and where the seams still are."

## 1. Hook Registration Matrix (Current State)

After the 2026-09-05 reduction, the active hook surface looks like this:

| Event                       | Claude                    | Codex                     | Symmetric?                   |
| --------------------------- | ------------------------- | ------------------------- | ---------------------------- |
| `PreToolUse` matcher=`Bash` | `pretooluse-deny-bash.sh` | `pretooluse-deny-bash.sh` | Shared script (consolidated) |

Removed from both sides on 2026-04-29 for symmetry:

- Claude: `claude-observe.sh` (continuous-learning observation),
  `claude-detect-project.sh`, `claude-precompact-save.sh`
  (handoff snapshot writer), `claude-sessionstart-reload.sh`
  (handoff snapshot reader).
- Codex: `codex-sessionstart-reload.sh`, `codex-stop-save.sh`,
  `codex-posttooluse-review.sh`.

Removed on 2026-09-05 by user request:

- Claude role-write deny hook.
- Codex write-tool observer hook.
- Shared UserPromptSubmit context hook.

Both runtimes now share the same minimal hook surface: one Bash PreToolUse
deny.

## 2. Intentional Asymmetries

As of the 2026-09-05 hook reduction, no role/write hook asymmetry remains in
active configuration.

### 2.1. Codex Role Configuration Is Not Role-Based Enforcement

Codex CLI v0.145.0 stabilizes multi-agent role configuration: `[agents]` can
set subagent model, reasoning effort, and concurrency, and generated agent
files provide per-role prompts. That is useful for assigning work, but it is
not an authorization signal.

Keep the shared policy in PanePals's builtin default or an explicit complete
custom `panepals.md`, the local fallback prompt, and the common
Bash deny hook. If runtime-level role/write enforcement returns later, document
the runtime-specific transport reason at that time.

## 3. Direction We Want To Keep Pulling In

After the 2026-09-05 reduction, the active hook surface contains only the
runtime-agnostic Bash deny hook. The same lens applies to anything new:

- A new hook event that both runtimes can deliver under the same
  schema should ship as one script in `scripts/` with no runtime
  prefix.
- A new hook event that requires runtime-specific preprocessing
  (e.g. payload shape differs) should still live in one script,
  with a small runtime-specific shim that normalises the payload
  before delegating.
- A behavior that fits in the prompt path (per
  `agent-config-philosophy.md` principle 1) should live there
  rather than become a third hook script.

The script directory naming convention remains:

| Prefix        | Meaning                                                    |
| ------------- | ---------------------------------------------------------- |
| `claude-*.sh` | Claude-only by design.                                     |
| `codex-*.sh`  | Codex-only by design.                                      |
| `common-*.sh` | Shared, parameterised by runtime arg.                      |
| `<no prefix>` | Shared, runtime-agnostic (e.g. `pretooluse-deny-bash.sh`). |

A script with a `claude-` or `codex-` prefix should be readable as a
declaration: "this is intentionally not shared, here is the reason."
Drift between two same-named-modulo-prefix scripts is the warning
sign that we owe a consolidation pass.
