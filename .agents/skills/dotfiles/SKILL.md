---
name: dotfiles
license: MIT
metadata:
  version: "1.0.1"
description: |
  USE FOR: Maintaining this dotfiles repository and its managed
  environment: machine setup and recovery, Nix/Home Manager,
  terminal/editor settings, and Claude/Codex configuration, hooks,
  MCP and Skill management.
  DO NOT USE FOR: Work in unrelated repositories or routine PanePals
  team coordination.
---

# Dotfiles Maintenance

Read the relevant source and Git status. Use an isolated worktree. Follow
[Contributing](../../../CONTRIBUTING.md) for checks on macOS and Ubuntu.
Report what ran, including any unverified host behavior.

After setup, agents may run `nix run '.#switch'` for user changes.
Leave system activation, login and restarts to the operator.

## 1. Choose a task

- [Daily commands](references/machine-operations.md#6-daily-usage),
  [setup and recovery](references/machine-operations.md),
  [macSKK](references/machine-operations.md#61-macskk-maintenance),
  [clipboard](references/machine-operations.md#10-clipboard-from-ubuntu-to-a-mac)
- [Tailscale and SSH access](references/tailscale-operations.md),
  [commit signing](references/machine-operations.md#211-macos-commit-signing)
- [Configuration ownership](references/agent-configuration.md),
  [command approval](references/agent-command-approval-design.md),
  [client updates](references/harness-updates.md)
- [Agent Skills authoring](references/agent-configuration.md#6-skill-maintenance)
  for Waza readiness checks, validation and Skill publishing,
  [missing tools](../../../skills/missing-tools/SKILL.md)
- [VDE layout](references/agent-configuration.md#53-vde-layout) and
  `panepals skill tmux-operations` for live panes

Use PanePals for Git, records, coordination and review. Keep worktrees
under the intended parent workspace. The installed `panepals.md` defines
roles, topology and authority.
