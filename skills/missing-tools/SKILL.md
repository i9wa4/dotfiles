---
name: missing-tools
license: MIT
metadata:
  version: "1.0.0"
description: |
  USE FOR: Resolve a missing command, command not found error, or PATH
  mismatch between a login shell and an agent shell in a Nix environment.
  DO NOT USE FOR: Application errors when the command already runs.
---

# Missing Tools

Check `command -v <command>` in the affected shell. If the command only works
in a login shell, retry a simple command with `zsh -lc '<command>'`.

## 1. Run a missing command

Try these in order and stop at the first option that works.

1. Use the project's trusted direnv environment with `direnv exec . <command>`.
2. For a one-off run, use [comma](https://github.com/nix-community/comma)
   to find the command in nixpkgs with `, <command>`.
3. For a known package, run `nix run 'nixpkgs#<package>' -- <args>`.
4. For several commands, use `nix shell 'nixpkgs#<package>'`.

Avoid ad hoc global installs. For a permanent dependency, propose a change
to Home Manager in the dotfiles repository. Leave activation to the user.

Adapted from
[ryoppippi's missing-tools guide](https://github.com/ryoppippi/dotfiles/blob/main/agents/skills/missing-tools/SKILL.md).
