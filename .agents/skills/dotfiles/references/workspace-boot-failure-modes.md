# Boot Failure Modes

Failure modes, root causes, and mitigations for agent-driven workspace boot.
Source context: empirical 2026-05-08 observation. The historical session
rename observations below are superseded: current `z` navigation does not
rename tmux sessions.

## 1. Shell Not Ready When Commands Are Injected

**Root cause:** `config/zsh/zoxide.zsh` and the snippet widgets are sourced late
in interactive zsh initialization. A fresh tmux pane may still be starting when
another process sends it commands.

**Symptom:** `z` or an interactive widget is unavailable when the command is
processed, or a pane capture shows only earlier output. A retained numeric tmux
session name is expected and does not indicate failed initialization.

**Historical evidence:** In 2026-05, a 2s delay preceded a failed rename
check. After zsh initialization completed, the old
`__z_tmux_rename_for_dir` function was available. That function has since been
removed. The old rename result cannot establish whether current navigation has
completed.

**Mitigation:** Allow zsh initialization to finish and inspect the prompt or
`type z` before depending on `z`. After navigation, verify the target with
`pwd` in that pane. Resolve snippets from current config and send their expanded
commands directly for automation.

**Example diagnostic commands:**

```bash
tmux send-keys -t "$PANE_ID" 'type z; pwd' Enter
sleep 2 && tmux capture-pane -t "$PANE_ID" -p | tail -8
```

Read the output for the loaded `z` function and current directory; do not infer
readiness from the session name or from elapsed time alone.

## 2. Interactive Snippet Injection Failure

**Root cause:** `snippet-magic-space` is a ZLE widget registered via
`bindkey " " snippet-magic-space` (`config/zsh/snippet.zsh`). ZLE widgets only
fire after the target pane has finished zsh initialization and is sitting at an
interactive prompt. `tmux send-keys` injects keystrokes into a pane's input
buffer, so snippet expansion is not a reliable automation boundary.

**Symptom:** Sending `vp` then Space via `tmux send-keys` does not expand to
`vde-layout preset-p`; the literal characters
`vp` are sent.

**Mitigation:** Use direct vde-layout invocation for all agent-driven
automation:

```bash
tmux send-keys -t "$PANE_ID" 'vde-layout preset-p' Enter
```

This produces identical end state to the interactive snippet path.

## 3. Navigation Completion Is Separate from Session Naming

**Root cause:** `tmux send-keys` queues input; it does not wait for the target
shell to complete `z <dir>`. The current navigation wrapper does not rename the
session.

**Symptom:** A pane capture taken immediately after injection can show the old
prompt or directory. A numeric or manually chosen session name can remain after
successful navigation.

**Mitigation:** Wait for the shell command to complete, then verify `pwd` in the
target pane. Check the tmux session name only when confirming preservation of a
chosen name. Do not use it as a navigation-completion signal.

## 4. WAL Bloat from Codex Multi-Pane Sessions

**Root cause:** Each codex pane appends to
`$HOME/.codex/logs_2.sqlite-wal`. With
6-7 codex panes active, WAL files grow rapidly.
`PRAGMA wal_checkpoint(TRUNCATE)` cannot truncate while live `.codex-wr`
processes hold the WAL open.

**Symptom:** Disk space consumed by `$HOME/.codex/logs_2.sqlite-wal`;
checkpoint
truncation fails.

**Mitigation:** Cross-reference
`.agents/skills/dotfiles/references/codex-optimization-tracking.md` WAL runbook.
Do not reproduce the runbook here.
