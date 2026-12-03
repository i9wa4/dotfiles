# Boot Failure Modes

Failure modes, root causes, and mitigations for agent-driven workspace boot.
Source context: empirical 2026-05-08 observation.

## 1. Shell Not Ready When `z` Is Injected

A fresh tmux pane may still be initializing zsh when commands are injected.
The historical 2026-05 check observed that a 2s wait did not load the old
navigation wrapper. A numeric session name is now expected after navigation;
it cannot signal shell readiness. Verify `type z` before relying on the command,
then verify `pwd` in the target pane after navigation.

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

## 3. WAL Bloat from Codex Multi-Pane Sessions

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
