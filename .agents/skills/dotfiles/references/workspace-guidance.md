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

## 2. Boot Procedure

### 2.1. Agent-Driven Boot (9 steps)

For a vde-layout workspace, the expected end-user flow is:

```text
new tmux session -> target directory -> <boot snippet>
```

The boot snippet is a short zsh keyword (currently `vp` for the codex-featured
team and `vw` for the claude team). When driving that flow from another agent
pane, resolve the snippet from the repo's current configuration, then send the
expanded vde-layout command directly. Do not rely on interactive snippet
injection from non-interactive shells, and do not trust hardcoded examples in
this skill over the config files.

Resolution order for the boot snippet:

1. Inspect `config/zsh/snippet.zsh` and find the `vde-layout` snippets
   (keywords such as `vp` and `vw`).
2. Inspect `config/vde/layout.yml` for every `vde-layout <preset>` referenced
   by the chosen snippet.
3. Send the snippet command exactly as resolved, unless the user requested a
   different preset.

After resolving the snippet, boot the session:

1. Create session and capture pane id:

   ```bash
   PANE_ID=$(tmux new-session -d -P -F '#{pane_id}' -s <session-name>)
   ```

2. Wait 5s minimum for zsh init, zoxide.zsh, and snippet widgets to fully
   initialize in the new pane. (Empirically confirmed: 2s is insufficient; see
   `workspace-boot-failure-modes.md`)

3. Navigate to the target directory:

   ```bash
   tmux send-keys -t "$PANE_ID" "z <repo-basename-or-dir>" Enter
   ```

4. Wait 3-4s for the chpwd hook and `__z_tmux_rename_for_dir` to fire.

5. Verify pwd:

   ```bash
   tmux send-keys -t "$PANE_ID" "pwd" Enter
   sleep 1 && tmux capture-pane -t "$PANE_ID" -p | tail -5
   ```

6. Verify session rename:

   ```bash
   tmux display-message -t "$PANE_ID" -p '#{session_name}'
   ```

7. Execute the resolved snippet end state by sending the expanded vde-layout
   command directly. For the codex-featured team (`vp`) this is currently:

   ```bash
   tmux send-keys -t "$PANE_ID" \
     'vde-layout env-a' Enter
   ```

   Each team preset already includes its messenger and starts clients directly
   without an initial role message. Read common/role instructions in complete
   POP archives. Do not prepend a second messenger preset.
   PanePals configuration is independent of this launcher and is authored in
   `panepals help config`.

8. Wait 8-12s for vde-layout to materialize all panes.

9. Verify topology:

   ```bash
   tmux list-windows -t <session>
   tmux list-panes -t <session> -a -F "#{window_index} #{pane_title} #{pane_current_command}"
   ```

### 2.2. Human-Driven Boot

The human types the snippet keyword (for example `vp`) + Space in interactive
zsh. `snippet-magic-space` expands it to the full vde-layout command, then
Enter executes it. Both paths arrive at identical end state.

Source: `config/zsh/snippet.zsh`, `config/vde/layout.yml`
See also: `workspace-boot-failure-modes.md`

## 3. Current Boot Snippets

| Snippet | Expansion          | Team                |
| ------- | ------------------ | ------------------- |
| `vp`    | `vde-layout env-a` | codex-featured team |
| `vw`    | `vde-layout env-b` | claude team         |

Per-pane models and reasoning efforts are defined in
`config/vde/layout.yml` and change often; resolve them from the config at
boot time instead of trusting any snapshot here. Zsh snippets:
`config/zsh/snippet.zsh`. See also: `workspace-vde-layout-internals.md`

## 4. Session Naming

`__z_tmux_rename_for_dir` is defined in `config/zsh/zoxide.zsh`.

Trigger paths:

- `z <dir>` calls `__z_cd()` which calls `__z_tmux_rename_for_dir()`
- `^g` (`__zoxide_zi_widget`) calls `__z_tmux_rename_for_dir()` directly,
  bypassing `__z_cd()`

`zi` reaches the same function through `__z_cd()`.

Rename rules:

- The name comes from the full HOME-relative path of the directory. Each path
  component is encoded and the components are joined with `--`.
- `.` becomes `_`, and single hyphens inside a component stay as they are.
  Literal underscores, percent signs, hyphens at either end of a component,
  hyphens in a run of two or more, and any byte that is not an ASCII letter or
  digit become `%XX`. Common repository and worktree names contain no `%XX`.
- Examples: `ghq/github.com/i9wa4/dotfiles` becomes
  `ghq--github_com--i9wa4--dotfiles`, and
  `ghq/github.com/i9wa4/dotfiles/.worktrees/issue-500-test` becomes
  `ghq--github_com--i9wa4--dotfiles--_worktrees--issue-500-test`.
- HOME itself and directories outside HOME keep the current session name.
- If another session already has the generated name, the current session keeps
  its name. The other session is never renamed. Navigation still succeeds.
- Only fires when `$TMUX` is set.
- `status-left-length` is 160 in `config/tmux/tmux.conf`, so long names stay
  visible in the status line.
- Naming examples are checked by
  `scripts/validation/test-tmux-session-name.zsh`.

Note for agent callers: look up the session name with
`tmux display-message -p '#{session_name}'` or
`tmux list-sessions -F '#{session_id} #{session_name}'` instead of building it
by hand, and quote it when passing it to tmux commands. Use `=<name>` to match
the name exactly.

## 5. Worktree Lifecycle

Use the pinned PanePals `git-github-operations` Skill for Issue/PR worktree
creation, reuse, verified base/upstream and publication. Keep the checkout in
the intended parent workspace so PanePals directory hierarchy remains correct.
This repo-local reference covers tmux navigation. Machine activation remains a
separate operation.

## 6. Navigation Primitives

- `z <keyword>` — zoxide wrapper (`config/zsh/zoxide.zsh`); triggers session
  rename on cd
- `^g` / `__zoxide_zi_widget` — fzf picker merging zoxide + ghq sources; calls
  `__z_tmux_rename_for_dir` directly
- `zi [keywords...]` — interactive fzf version of `z`
- `git worktree list --porcelain` — native inventory of registered checkouts;
  combine with `git status`, `git rev-list` and `gh` when needed.

`z` and `zi` are current-shell wrappers, including inside tmux; they do not
switch sessions. `zi` merges zoxide order with missing `ghq list -p` paths into
plain fzf rows. `z` without arguments opens `zi`; `z -` is `cd -`; a directory
argument jumps directly, otherwise keyword lookup falls back to `zi` when
needed. Ctrl-G runs the same picker and directory/session-name path. Raw zoxide
is not the outer navigation command.

## 7. Common tmux Pane Operations

For pane send-keys, capture-pane, hook-bypass via load-buffer + paste-buffer,
and monitoring patterns, see `workspace-tmux-pane-operations.md`.

Key rules:

- Add `sleep 1` between consecutive `send-keys` calls
- Always use pane IDs (`%N` format) for reliable targeting
- For hook-blocked content: write to file, then
  `tmux load-buffer <file> && tmux paste-buffer -t %N && tmux send-keys -t %N Enter`

## 8. Runtime Notes

- Codex logs WAL bloat was fixed upstream in 0.142.0; see
  `.agents/skills/dotfiles/references/codex-optimization-tracking.md` §1.3 for
  the resolution note and the archived runbook pointer

## 9. Reference Index

- [Pane Operations](workspace-tmux-pane-operations.md)
- [Boot Failure Modes](workspace-boot-failure-modes.md)
- [VDE Layout Internals](workspace-vde-layout-internals.md)
