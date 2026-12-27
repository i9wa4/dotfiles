# PanePals migration and rollback

Dotfiles uses the `panepals` input from
[i9wa4/tmux-panepals](https://github.com/i9wa4/tmux-panepals).
Keep the binary and Skills on the same locked revision. Use this guide
for machines still on the old layout or when rollback is necessary.
The [upstream migration](https://github.com/i9wa4/tmux-panepals/issues/1125)
owns state conversion, conflict handling and recovery. A repository update
alone cannot establish that a machine has migrated.

## 1. Check the machine before changing it

Home Manager links `$HOME/.config/tmux` and `$HOME/.config/vde` directly to
`config/tmux` and `config/vde` in the primary checkout. Checking out new
status commands or role presets there changes the linked source immediately.
Prepare the candidate in an isolated worktree. Keep the linked checkout on
the compatible revision until the installed binary and state are ready.

Before an authorized migration, record the source revision, installed
generation, binary, selected configuration, session and pane bindings.
Quiesce affected panes and stop new mail. Record pending replies, approvals,
drafts and their message IDs. Preserve the state snapshot and archives.
A notification or mailbox count cannot establish that an obligation is met.

## 2. Migrate and verify

Check custom roots before using these defaults.

- Configuration moves from `$HOME/.config/tmux-a2a-postman/` to
  `$HOME/.config/panepals/`. A custom `postman.md` becomes `panepals.md`.
- State moves from `$HOME/.local/state/tmux-a2a-postman/` to
  `$HOME/.local/state/panepals/`. Keep both roots for rollback.

Activate the candidate from the isolated worktree only with authorization.
Check the installed executable and selected configuration. Follow the
upstream procedure in its specified order. Once the package and state are
ready, advance the linked source and load the new tmux and VDE configuration.
Preserve client, model, effort, approval and role assignments.

Before resuming mail, verify native pane bindings, status, full POP archive
reads, exact replies and approval routing in the target session. Record
installed and live results separately from source and CI checks.

## 3. Roll back

If the linked source changes too soon or validation fails, stop new work.
Restore the saved tmux and VDE source versions before the old installed
generation. Follow the upstream rollback order using the recorded snapshot
and binary. Retain both state roots, archives and unresolved obligations.
Avoid a broad Git reset or any automatic reassignment of pending work.
