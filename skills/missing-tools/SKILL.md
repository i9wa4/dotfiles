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

# Missing tools

Check `command -v <command>` in the affected shell. For a login-only
command try `zsh -lc '<command>'`. Otherwise stop at the first match.

1. Trusted project environment — `direnv exec . <command>`
2. Unknown package — `, <command>` with
   [comma](https://github.com/nix-community/comma)
3. Known package — `nix run 'nixpkgs#<package>' -- <args>`
4. Multiple commands — `nix shell 'nixpkgs#<package>'`

For permanent tools, propose a Home Manager change in dotfiles.
Follow the repository's activation rules. Avoid ad hoc global installs.

Adapted from
[ryoppippi's missing-tools guide](https://github.com/ryoppippi/dotfiles/blob/main/agents/skills/missing-tools/SKILL.md).
