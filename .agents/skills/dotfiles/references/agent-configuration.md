# Agent configuration

Use the [dotfiles Skill](../SKILL.md) in this repository. Claude reads the
same source through `.claude/skills/dotfiles`. For global installs, see
[Skill maintenance](#6-skill-maintenance).

## 1. Source ownership

Support the current configuration only. Breaking changes are acceptable.
When replacing a setting, command or path, update its consumers, tests and
documentation together. Remove old aliases, fallback readers and migration
instructions unless the user explicitly requests compatibility. Report any
impact on existing data. Removing support does not authorize deleting data.

| Change                           | Edit                                                                                        |
| -------------------------------- | ------------------------------------------------------------------------------------------- |
| Pins and host composition        | `flake.nix`, `flake.lock`, `nix/flake-parts/modules/`                                       |
| System and user settings         | `nix/nix-darwin/` and `nix/home-manager/` respectively                                      |
| Client settings                  | `nix/home-manager/agents/{claude,codex}/default.nix`                                        |
| Both clients                     | `nix/home-manager/agents/shared/` for the AGENTS.md bootstrap, hooks, MCP and Skill sources |
| Team roles, routing and approval | PanePals and the selected `PANEPALS.md`                                                     |
| Terminal layout                  | `config/tmux/` for display and [VDE](#53-vde-layout) for the control window                 |

## 2. Operational boundaries

Keep secrets, local environments and generated files out of source control.
Preserve unrelated worktrees and local edits. Report source checks, builds,
activation and live client behavior separately.

Use the installed PanePals review procedure. Automate formatting, lint and
secret checks. Review trigger wording, cross-client behavior, failure paths
and rollback. Record the human decision before changing sandbox boundaries,
credentials, role authority, CI strategy or publication. Internal review
cannot authorize an external action.

## 3. Claude/Codex parity map

Check both clients when editing shared inputs. Keep common instructions in
the bootstrap or PanePals, procedures in Skills and enforcement in runtime
permissions and [Bash hooks](agent-command-approval-design.md).

- Both clients use default terminal titles and disable fast mode and surveys.
  Claude disables the alternate screen. Codex uses the PanePals
  `--no-alt-screen` preset for native scrollback.
- Claude suppresses attribution and built-in Git instructions, denies
  `AskUserQuestion` and overrides compaction at 70%. Codex uses default
  compaction. Use the PanePals Git Skill for shared workflows.
- Both use `shared/mcp-servers.nix`. Claude account connections and Codex
  Apps have separate settings.

## 4. Working rules

- Keep Claude settings writable and preserve unmanaged global state.
  Check [permissions](https://code.claude.com/docs/en/permissions)
  and [hook registration](https://code.claude.com/docs/en/hooks).
- Codex owns project trust. Activation preserves project settings and hook
  reviews. Test a fresh profile and a second switch with existing decisions.
  Never grant trust based on a directory scan.
- Use [client updates](harness-updates.md) to review releases and record
  retest conditions. Use [Herdr upstream](https://github.com/herdrdev/herdr)
  for general usage.

### 4.1. Claude workspace trust

If a Bash hook runs under `claude -p` but disappears interactively,
check the affected project's `hasTrustDialogAccepted` in
`$HOME/.claude/.claude.json`. This per-machine state is outside Nix.
Claude Code 2.1.69 exhibited this behavior. Check new project entries
individually.

Only repair trust on explicit request. Back up the file privately before
changes. Have the operator review the project and accept its trust prompt
if appropriate. Leave unrelated projects untouched. Restart the affected
session, verify that project's flag and compare interactive and
noninteractive hook behavior using a harmless command. If both fail,
check hook registration, executable availability and client diagnostics.
Restore the backup if required after checking for intervening changes.

## 5. PanePals integration

nix-overlay pins the PanePals binary and the matching Skills commit together.
After its update PR merges, run `nix run '.#update'` and `nix run '.#switch'`,
then check `panepals version`.

A custom `PANEPALS.md` replaces the built-in policy. Compare it with
`panepals help config default` before adopting changes. Read the full POP
result for role instructions. Titles and layout grant no authority.

At the approved PanePals cutover, rename any custom `panepals.md` to
`PANEPALS.md` in the existing XDG directory. Use a temporary name for the
case-only rename on case-insensitive filesystems. For a declarative override,
update both the Home Manager source and its `panepals/PANEPALS.md` target.
Home Manager deploys the tracked `panepals/HEARTBEAT.md` at that same cutover,
after the existing heartbeat launcher is stopped and its child has exited.

`launch-agents` sets `@panepals_role` on each pane. The border shows the
pane ID, role, command and live title. For a manual pane, set the role with
`tmux set-option -p @panepals_role builder` before starting the client.
PanePals uses the title only when the role option is unset. Within a
session and workspace, the lowest pane ID wins for a duplicate role. Run
`panepals skill tmux-operations` to inspect a pane, monitor a command or
send approved terminal input.

### 5.1. Optional tmux status integration

The second status row refreshes PanePals and renders the one-line result
even if refresh fails. Check stderr and the server context before relying
on cached status. Detached clients do not trigger redraws. See
`panepals help get-status`.

### 5.2. Optional top-level external channel

Run `panepals adapter slack` in a separate pane of the interface session.
See `panepals help external`. Preserve queues, receipts and checkpoints.
Verify the original sender and exact scope before acting. Local acceptance
cannot establish human receipt.

### 5.3. VDE layout

In interactive Zsh, `vm` expands to `vde-layout main`. It arranges the
current window for `caffeinate`, the Backlog browser and `vde-monitor`.
Use `command -v vde-layout` to check the binary supplied by nix-overlay.

`VDE_CONFIG_PATH` overrides `$XDG_CONFIG_HOME/vde/layout.yml` (default
`$HOME/.config/vde/layout.yml`). Home Manager links the directory to
[the checkout](../../../../config/vde/layout.yml). Edits take effect on
the next run without a switch. Each pane's shell expands variables in
the command text. The layout's `delay` is in milliseconds.

## 6. Skill maintenance

### 6.1. Choose a source

| Scope         | Source                        | Purpose                                      |
| ------------- | ----------------------------- | -------------------------------------------- |
| This checkout | `.agents/skills/dotfiles/`    | Host setup, recovery and agent configuration |
| Both clients  | `skills/missing-tools/`       | Locate commands in a Nix shell               |
| Both clients  | `skills/external-references/` | Read installed provider guides               |
| Both clients  | `skills/technical-writing/`   | Draft and review English and Japanese prose  |

[agent-skills.nix](../../../../nix/home-manager/agents/shared/agent-skills.nix)
also selects PanePals and third-party sources. Claude gets a linked bundle.
Codex gets individual links selected by `codexSources`. Reference packs
live in `~/.local/share/skills`.

**Before switching**, save authored files elsewhere. Activation removes
manual installs without backup from three directories under the user's home.
It manages `.claude/skills`, `.codex/skills` and `.local/share/skills`,
while preserving the Codex `.system` directory.

### 6.2. Edit and validate

Keep instructions short. Link detail from `references/`. When changing
triggers, update `evals/tasks/*.yaml` in the same change. Each Skill needs
an offline suite with `executor: mock`, positive and negative prompts,
and `trigger` graders. Include Japanese prompts when appropriate.

Run these checks before and after editing. Substitute the target directory.

```sh
skill=skills/technical-writing
waza --no-update-check check "$skill/SKILL.md" --format json
waza --no-update-check tokens check --strict "$skill/SKILL.md"
waza --no-update-check run "$skill/evals/eval.yaml"
git diff --check
```

Inspect `.skills[].ready`, link findings and token budgets even on success.
The suite checks selection, not model behavior. Pre-commit and flake checks
cover both trees. CI also checks packaging. Follow
[Releasing](../../../../RELEASING.md) only for a requested release.
