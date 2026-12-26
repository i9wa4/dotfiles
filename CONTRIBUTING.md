# Contributing

Use an isolated worktree. Read the
[dotfiles Skill](.agents/skills/dotfiles/SKILL.md) and the reference for the
area you are changing. Check both macOS and Ubuntu or WSL2 implications.

Stage new files so the flake can see them. Run the focused checks for the
changed area, then review the formatted diff.

```sh
nix fmt
nix flake check --print-build-logs
git diff --check
```

For flake or installed-agent changes, run `nix run '.#check'` as well.
See [Nix operations](.agents/skills/dotfiles/references/nix-operations.md)
for host-specific checks. Activation is a separate user action.

Submit a focused PR. Follow [Releasing](RELEASING.md) only when publishing
a requested version.
