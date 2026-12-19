# Agent Workspace

Use this skill to boot, navigate, and manage agent workspaces in tmux: session
creation, vde-layout preset boot, and pane operations.

## 1. Manual save and restore

The next Home Manager switch writes `~/.config/tmux-plugins.conf` with a loader
for the pinned `tmux-resurrect` source. Start a fresh tmux server after the
switch; no plugin installation step is needed. Snapshots stay under
<!-- private-content-scan: allow-next-line; generic tmux-resurrect snapshot path -->
`~/.local/state/tmux/resurrect`, outside the tracked `~/.config/tmux` symlink.

For one-time migration, save the current workspace with `prefix + Ctrl-s`
before the switch, keeping existing snapshots and plugin checkouts. After the
switch, test a fresh tmux server and use `prefix + Ctrl-r` to restore the saved
workspace. Verify sessions, layouts, working directories and Claude/Codex
startup arguments, then save and restore once more. Confirm clean setup on
macOS and Ubuntu without TPM or `prefix + I`. Only after verification, manually
remove the old `~/.local/share/tmux/plugins/tpm` and
`~/.local/share/tmux/plugins/tmux-resurrect` checkouts if present. Keep
snapshots and unrelated plugins.

Before reboot, press `prefix + Ctrl-s` to save. After reboot, start tmux and
press `prefix + Ctrl-r` to restore the most recent save. The save restores
sessions, windows, panes, titles, directories, and configured Claude/Codex
programs with their startup flags. It starts fresh agent conversations; it
does not resume old conversation IDs. Changes made after the last save are
lost. The existing VDE layouts and PanePals presets remain the source for new
workspaces and their role/model choices.

## 2. VDE presets

The human types a snippet keyword such as `vp` or `vw` and Space in interactive
Zsh. `snippet-magic-space` expands it to the corresponding `vde-layout`
command; Enter runs it. Resolve current presets from `config/zsh/snippet.zsh`
and `config/vde/layout.yml`.

## 3. Current Boot Snippets

| Snippet | Expansion          | Team                |
| ------- | ------------------ | ------------------- |
| `vp`    | `vde-layout env-a` | codex-featured team |
| `vw`    | `vde-layout env-b` | claude team         |

Per-pane models and reasoning efforts are defined in
`config/vde/layout.yml` and change often; resolve them from the config at
boot time instead of trusting any snapshot here. Zsh snippets:
`config/zsh/snippet.zsh`. See also: `workspace-vde-layout-internals.md`

## 4. Session naming

Successful `z`, `zi`, and Ctrl-G directory moves can rename the current tmux
session when the destination Git worktree root changes. Ordinary `cd`, canceled
or failed navigation, movement within one root, and movement outside Git do not
rename it. Names use HOME-relative encoded components separated by `--`;
collisions keep the current name. `z` and `zi` use stock zoxide queries, while
Ctrl-G also offers unseen ghq repositories. Check the installed behavior after
a separate Home Manager switch.

## 5. Worktree Lifecycle

Use the pinned PanePals `git-github-operations` Skill for Issue/PR worktree
creation, reuse, verified base/upstream and publication. Keep the checkout in
the intended parent workspace so PanePals directory hierarchy remains correct.
This repo-local reference covers tmux navigation. Machine activation remains a
separate operation.

## 6. Navigation

`config/zsh/navigation.zsh` initializes stock zoxide `z` and `zi` when
available. Ctrl-G remains the custom picker and lists unseen ghq repositories
before zoxide history. See the source for binding and picker behavior.

## 7. Common tmux Pane Operations

For pane send-keys, capture-pane, hook-bypass via load-buffer + paste-buffer,
and monitoring patterns, see `workspace-tmux-pane-operations.md`.

Key rules:

- Add `sleep 1` between consecutive `send-keys` calls
- Always use pane IDs (`%N` format) for reliable targeting
- For hook-blocked content: write to file, then
  `tmux load-buffer <file> && tmux paste-buffer -t %N && tmux send-keys -t %N Enter`

## 8. Runtime Notes

- Codex logs WAL bloat was fixed upstream in 0.142.0 and 0.143.0. Old sessions
  are cleared by hand with `codex delete` or archive
  (<https://github.com/openai/codex/issues/20230>).

## 9. Reference Index

- [Pane Operations](workspace-tmux-pane-operations.md)
- [Boot Failure Modes](workspace-boot-failure-modes.md)
- [VDE Layout Internals](workspace-vde-layout-internals.md)
