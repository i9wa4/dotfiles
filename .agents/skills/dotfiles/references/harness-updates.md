# Review Claude Code and Codex updates

Use the installed versions on the target host. Keep both "Last checked" lines in
this file.
[harness-version-gap](../../../../tools/go/harness-version-gap/main.go) reads
their exact labels. A targeted fix does not advance a full review.

## 1. Claude Code

Last checked Claude Code version: v2.1.325 (2026-11-16)

Compare `claude --version` with the
[Claude Code changelog](https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md).
Review [Claude settings](../../../../nix/home-manager/agents/claude/default.nix)
and the [shared hook](agent-command-approval-design.md).

- Leave `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` unset. It forced default permissions
  and unattended Bash exited 126. Retest only with explicit `allowedTools`
  and the actual launcher.
- Check whether new worktrees need local commits before changing
  `worktree.baseRef` from the default to `head`.
- Consider `DISABLE_UPDATES` if Nix must also prevent manual updates.
- Revisit `sandbox.network.deniedDomains` with a concrete domain policy.
  Evaluate `settings.autoMode.hard_deny` only if adopting auto mode.
- Verify live AGENTS.md discovery before changing the shared instructions.
  The v2.1.277 changelog and documentation disagreed.

## 2. Codex CLI

Last checked Codex CLI version: v0.167.1 (2026-11-16)

Compare `codex --version` with the
[Codex releases](https://github.com/openai/codex/releases). Review
[Codex settings](../../../../nix/home-manager/agents/codex/default.nix) and the
launch presets. The targeted v0.179.0 review kept default compaction and project
document discovery. Only Lazygit's read-only Ctrl-G run sets
`approval_policy=never`.

- Keep connector approval at `prompt`. Switching to `writes` needs a privacy
  decision because reads may expose private data.
- Before enforcing role-based writes, validate role lookup, write targets
  in tool payloads and blocking behavior in the running client.
- Revisit permission profiles when filesystem and network policies need
  separate controls, and `code_mode` once stable.
- Consider `openai_base_url` only for a custom endpoint. Add a shared stop
  handoff only if multi-day resume becomes routine.

## 3. How to update

1. Read every release since the last full review through the installed version.
   Check [client differences](agent-configuration.md#3-claudecodex-parity-map)
   and shared settings before editing.
2. Record enduring reasons next to the setting. Keep only unresolved choices
   and their retest conditions here. Verify changed behavior in each affected
   client and distinguish build results from live tests.
3. After a full review, update the relevant version and date above. Use the
   [previous decision ledger](https://github.com/i9wa4/dotfiles/blob/2a1d405113734bce069a3334f8e328e5a55cb453/.agents/skills/dotfiles/references/harness-updates.md#4-decision-ledger)
   for earlier choices, deferred candidates and their source links. Check
   current settings before reviving any of them.
