# Harness updates: Claude Code and Codex CLI

Status: written on 2026-12-14 with Claude Code 2.1.346 and Codex CLI 0.177.3
installed. The last checked versions below are behind those; a catch-up review
is pending.

This file keeps one record of how far the configuration follows each tool. The
per-version history that the old tracking notes held stays in Git, at the parent
commit:
<https://github.com/i9wa4/dotfiles/tree/304ebb28e043fde4a68e3e4e638b3a7d24b94f37/.agents/skills/dotfiles/references>

The two "Last checked" lines are machine-readable: keep their wording and date
format exactly.

## 1. Claude Code

Last checked Claude Code version: v2.1.325 (2026-11-16)

Applied to the configuration up to that version:

- `language`: English.
- `includeGitInstructions = false`: the built-in Git instructions stay off.
- `CLAUDE_CODE_DISABLE_FAST_MODE`: fast mode stays off.
- `CLAUDE_CODE_DISABLE_AUTO_MEMORY`: automatic memory stays off.
- `CLAUDE_CODE_DISABLE_ADAPTIVE_THINKING`: adaptive thinking stays off.
- `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN` (v2.1.132): the conversation stays in
  the terminal's native scrollback.
- `AskUserQuestion` denied (v2.1.200): the tool does not auto-continue, so a
  question would stall a turn.
- `cleanupPeriodDays = 50`: Claude's own age-based cleanup bounds old state.
- `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` left unset on purpose; see the first
  pending item.

Pending:

- Set `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` only together with an explicit
  `allowedTools` set. Until then it stays unset.
- `worktree.baseRef: "head"` (v2.1.133): the default became `fresh`; revisit
  once the branch that new worktrees start from is confirmed.
- `DISABLE_UPDATES=1` (v2.1.118): stricter than `DISABLE_AUTOUPDATER`;
  reasonable for a fully Nix-managed install.
- `sandbox.network.deniedDomains` (v2.1.113): an opt-in domain deny-list.
- `settings.autoMode.hard_deny` (v2.1.136): only if auto mode is ever adopted.

## 2. Codex CLI

Last checked Codex CLI version: v0.167.1 (2026-11-16)

Applied to the configuration up to that version:

- `model_auto_compact_token_limit`: set to 70% of the context window.
- `tui.terminal_title = []`: keeps the tmux pane title.
- `features.fast_mode = false`: Fast mode stays off (the feature defaults to
  enabled).
- Apps: all apps stay off and each connector's `default_tools_approval_mode` is
  `prompt`; the Slack entry exists with `enabled = false`.

Pending:

- Permission profiles in `config.toml` (v0.113.0): separate filesystem and
  network sandbox policies.
- `openai_base_url` override (v0.115.0): a custom API endpoint; no use today.
- `code_mode` experimental feature (v0.114.0): watch for stabilization.
- A handoff script at session stop (optional): only if multi-day resume becomes
  a regular workflow; it would be one shared script, not a second
  runtime-specific copy.

## 3. How to update

Read the release notes from the last checked version up to the installed one
(`claude --version`, `codex --version`):
<https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md> and
<https://github.com/openai/codex/releases>. Apply what matters to the Nix
configuration in nix/home-manager/agents/claude/default.nix and
nix/home-manager/agents/codex/default.nix, with a short comment next to a
setting that needs its reason kept. Then change the "Last checked" line to the
installed version and today's date, and add one line under "Applied" or
"Pending" for each decision. Do not copy per-version history here; Git keeps it.
