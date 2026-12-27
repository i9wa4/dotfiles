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

This Skill is local to this repository. Read the relevant source, reference and
Git status before editing. Work in an isolated worktree for changes. Keep the
macOS Apple Silicon and Ubuntu 24.04 targets in view. Use repository checks
for the changed surface; run `nix flake check` for flake or installed-agent
changes. Report actual results and remaining limits.

After setup, agents may run `nix run '.#switch'` for Home Manager changes.
For system changes, tell the user which command to run and why. Leave
`switch-darwin`, `switch-ubuntu` and `apt-upgrade` to the user.

## 1. References

- [Machine setup](references/machine-operations.md) and
  [Nix operations](references/machine-operations.md#6-daily-usage)
- [Agent configuration and review](references/agent-configuration.md)
- [Claude workspace trust](references/agent-configuration.md#41-claude-workspace-trust)
- [Skill Management](references/agent-configuration.md#6-skill-maintenance) —
  authoring, Waza validation and publishing.
- `panepals skill tmux-operations` for live pane inspection and input
- [VDE layout](references/agent-configuration.md#53-vde-layout)
- [macSKK](references/machine-operations.md#61-macskk-maintenance),
  [Clipboard](references/machine-operations.md#10-clipboard-from-ubuntu-to-a-mac),
  [Tailscale](references/tailscale-operations.md) and
  [Missing tools](../../../skills/missing-tools/SKILL.md)

Use pinned PanePals Skills and CLI help for Git, communication, records and
review. Keep worktrees under the intended parent workspace. The installed
`panepals.md` defines roles, topology and authority. Dotfiles selects and
wires it into both clients.
