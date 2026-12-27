# Contributing

Use an isolated worktree. Read the
[dotfiles Skill](.agents/skills/dotfiles/SKILL.md) and the reference for the
area you are changing. Check both macOS and Ubuntu implications.

Stage new files so the flake can see them. Run the focused checks for the
changed area, then review the formatted diff.

```sh
nix fmt
nix flake check --print-build-logs
git diff --check
```

After changing Go dependencies or imports, run `go -C tools/go mod tidy` and
`go -C tools/go mod vendor`. Commit the updated module files and
`tools/go/vendor/` together.

See
[Nix operations](.agents/skills/dotfiles/references/machine-operations.md#6-daily-usage)
for host-specific checks. Activation is a separate user action.

Submit a focused PR. Follow [Releasing](RELEASING.md) only when publishing
a requested version.
