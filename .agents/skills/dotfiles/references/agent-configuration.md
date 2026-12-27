# Agent Configuration

This repository manages the macOS Apple Silicon and Ubuntu 24.04
engineering environment with Nix. The checked-in configuration binds terminal,
editor, shell, Claude Code, Codex and tmux behavior to repeatable machine
profiles. The repo-local [dotfiles Skill](../SKILL.md) is its maintenance entry;
`.claude/skills/dotfiles` points to the same source for Claude Code. It is not
globally installed or loaded in unrelated repositories.

## 1. Source ownership

Support the current configuration only. Breaking changes are acceptable.
When replacing a setting, command or path, update its consumers, tests and
documentation together. Remove old aliases, fallback readers and migration
instructions unless the user explicitly requests compatibility. Report any
impact on existing data. Removing support does not authorize deleting data.

- `flake.nix` and `flake.lock` pin dependencies. `nix/flake-parts/modules/`
  chooses host composition and top-level outputs. `nix/nix-darwin/` owns common
  macOS system settings. `nix/home-manager/` owns user-session tools and
  cross-platform behavior.
- `nix/home-manager/agents/shared/agent-skills.nix` selects the
  dotfiles-authored personal/global Skills, the pinned PanePals distribution,
  active third-party Skills and reference-only provider packs. It emits Claude
  and Codex installations; generated home directories are outputs, not sources.
- `nix/home-manager/agents/shared/AGENTS.md` is the small notification
  bootstrap for both clients. The pinned PanePals binary supplies the team
  contract, HelpDocs, Skill bodies and resources. A complete custom
  `panepals.md` shadows its builtin default; adopting a new default therefore
  requires an explicit source/installation decision.
- `nix/home-manager/agents/shared/bash-hook.nix` runs the syntax guard
  and shared permission hook. Runtime-specific settings belong
  to `agents/claude/default.nix` and `agents/codex/default.nix`, with a stated
  reason for a product-only difference.
- `config/tmux/` formats pane borders and status. PanePals owns team
  layouts, role assignments and workspace routing.
  [VDE](#53-vde-layout) arranges the local control window.

## 2. Operational boundaries

Use Nix-managed or portable tools where shared behavior matters. Keep secrets,
local virtual environments, generated outputs and machine-specific values out
of public source. Keep active edits in a dedicated worktree. Preserve unrelated
and dirty worktrees. Generic Git/GitHub, records, review and communication
procedures belong to the matching PanePals Skills or CLI help, while this Skill
owns repository setup, Nix, hooks, editor/terminal settings and integration.
Source changes, Nix evaluation, installed-machine activation and live agent
behavior are different evidence stages; report each separately.

PanePals assigns roles and review routes. Pane titles and VDE layout do
not grant authority. Preserve scoped human approval and check the concrete
target and runtime permissions before an effect. Use repository-relative
paths or stable URLs in public reports.

### 2.1. Review responsibilities

The
[six review stages](https://zenn.dev/kenimo49/articles/code-review-6-stages-ai-human-boundary)
have different owners. A designated reviewer can complete an internal review.
Human authorization still governs external actions.

1. **Format** — run the repository formatters and check the diff.
2. **Lint** — require the deterministic CI, secret and policy checks.
   Record any scoped exception. Automate repeated mechanical findings.
3. **Style** — a responsible reviewer checks local conventions, trigger
   wording, reader needs and consistency across clients.
4. **Logic** — the owner checks requirements, edge cases and focused
   evidence. Include failure behavior, existing data and rollback.
5. **Design** — the human or designated owner decides which module owns
   a behavior. Explain cross-module changes and their effects.
6. **Architecture** — record the human decision before changing sandbox,
   credentials, role authority, CI strategy or publication boundaries.

AI review informs these decisions. Follow the installed PanePals review
procedure for perspective selection, coverage and final aggregation.

## 3. Claude/Codex parity map

The shared Nix sources target comparable worker behavior. These rows describe
current source configuration; they do not prove live machine activation.
Update them when changing either runtime's setting.

| Intent                     | Claude source                            | Codex source                                     | State                              |
| -------------------------- | ---------------------------------------- | ------------------------------------------------ | ---------------------------------- |
| Co-author attribution      | `attribution.commit/pr=""`               | Unmanaged                                        | Claude only                        |
| Fast mode off              | `CLAUDE_CODE_DISABLE_FAST_MODE=1`        | `features.fast_mode=false`                       | Aligned                            |
| Feedback survey off        | `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1`  | `feedback.enabled=false`                         | Aligned                            |
| Terminal title updates     | Claude Code defaults                     | Codex defaults                                   | Aligned                            |
| Autocompact                | `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=70`     | Codex defaults                                   | Runtime-specific                   |
| Native terminal scrollback | `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1` | PanePals presets: `--no-alt-screen`              | Aligned through different settings |
| Git guidance               | `includeGitInstructions=false`           | PanePals `git-github-operations` Skill installed | Shared source of authority         |
| Ask-to-continue tool       | `AskUserQuestion` denied                 | No equivalent configured tool                    | Claude-only control                |

`nix/home-manager/agents/claude/default.nix`,
`nix/home-manager/agents/codex/default.nix` and the selected PanePals
configuration are the authoritative settings. Both clients receive local
MCP definitions from `shared/mcp-servers.nix`. Claude.ai account connections
and Codex Apps are separate from that local server list.

## 4. Working rules

Keep instructions common to both clients in the shared bootstrap or
PanePals contract. Put procedures in Skills. Enforce command boundaries in
the sandbox, permissions and hooks. A role prompt cannot enforce them.
Edit the Nix sources under `nix/home-manager/agents/`. Check both clients
for drift after changing shared inputs.

- `shared/agent-skills.nix` links the active bundle to `~/.claude/skills`.
  Codex gets individual links for `codexSources` so it can maintain `.system`.
  `external-references` reads the separate `~/.local/share/skills` inventory.
  `switch` removes manual installs in these three global directories without
  a backup. Keep authored Skills in source control outside those directories.
- Claude settings come from `claude/default.nix`. Check native permission rules
  against the shared lists. Review destructive operations and access to
  sensitive files separately. See
  [Claude permissions](https://code.claude.com/docs/en/permissions) and
  [hooks](https://code.claude.com/docs/en/hooks).
- Codex activation combines static settings with dynamic trusted projects.
  Preserve local hook review decisions across rebuilds. Check the explicit
  `codexScriptsDir` inputs and hook registration in `codex/default.nix`.
  Keep one shared hook. Avoid copying deny patterns into prefix rules
  that cannot distinguish commands from quoted message text.
- Both clients run the syntax check before permission evaluation. Passing the
  guard grants no permission. Do not rely on hook ordering across separate
  registrations or assume Codex will prompt on an ask result. See
  [command approval and Bash hooks](agent-command-approval-design.md).
- Check `claude --version` and `codex --version` before reviewing
  [Claude changes](https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md)
  or [Codex releases](https://github.com/openai/codex/releases). Compare
  against [Harness Updates](harness-updates.md) through the installed
  version. Record decisions next to the settings and update the last
  checked versions only after a full review.
- Use [Herdr upstream](https://github.com/herdrdev/herdr) for general usage.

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

Dotfiles selects the PanePals binary and matching Skills from the same
flake input. The updater follows stable releases of `i9wa4/tmux-panepals`
and preserves an exact candidate commit. Check the installed binary before
troubleshooting a machine. A new pin takes effect after activation.

PanePals owns routing, role instructions, mailbox state and approvals.
Read `panepals help config default` for the complete built-in policy.
A custom `panepals.md` replaces that policy. Start from a full copy and
select it consistently across clients. Starting a client is independent
of configuration selection. Read the complete POP result for role policy.

`launch-agents` sets `@panepals_role` on each pane. The border shows the
pane ID, role, command and live title. For a manual pane, set the role with
`tmux set-option -p @panepals_role builder` before starting the client.
PanePals uses the title only when the role option is unset. Within a
session and workspace, the lowest pane ID wins for a duplicate role. Run
`panepals skill tmux-operations` to inspect a pane, monitor a command or
send approved terminal input.

### 5.1. Optional tmux status integration

The second status row in `config/tmux/tmux.conf` runs these commands
in the same server context.

```sh
panepals get-status --refresh >/dev/null
panepals get-status --oneline
```

The shell passes the socket and server PID and clears `TMUX_PANE`.
The renderer still runs when refresh fails or is busy. Check stderr in
that server before treating a cached value as current. Redraws do not
schedule refreshes for detached clients. Status visibility grants no
routing authority. See `panepals help get-status` for the installed
contract.

### 5.2. Optional top-level external channel

Use the [PingPals Slack guide](../../../../tools/go/pingpals-slack/README.md)
for setup, queue locations and retry behavior. Check `panepals help external`
before changing a binding.

- PanePals owns the local mailbox and correlates requests with replies.
- `pingpals-slack listen` queues live Slack events. `pingpals-slack sync`
  runs in the interface's tmux session, imports pending messages,
  recovers missed top-level owner-channel posts and sends outgoing replies.
- `godaemon` supervises the listener and schedules one-shot sync runs.
  Run only one sync worker per binding.

Preserve the queue, receipts and history checkpoint across restarts.
History cannot recover thread-only replies or personal alerts.
An interrupted delivery can repeat. Check the original Slack post and
sender before relying on their authority. Local acceptance does not prove
Slack delivery or human receipt. Only an exact decision for the pending
scope authorizes an action.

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

### 6.1. Workflow

1. Inspect the applicable Skill root, validation harnesses, the target Skill,
   and `git status`.
2. Edit only requested skill sources and necessary pointers. Keep `SKILL.md`
   short; move optional detail to references.
3. Keep the Skill's offline trigger eval under its own `evals/` in sync:
   update `tasks/*.yaml` prompts when USE FOR / DO NOT USE FOR triggers
   change. For a new skill, scaffold with
   `waza new eval <name> --output skills/<name>/evals/eval.yaml`, set
   `executor: mock`, and use `trigger` graders (deterministic, no model).
4. Check the target before and after edits. Substitute the Skill directory
   for `skills/example` in the commands below.
5. Report remaining findings. Follow [Releasing](../../../../RELEASING.md)
   for tag checks and GitHub Release creation.

### 6.2. Troubleshooting

```sh
waza --no-update-check check skills/example/SKILL.md --format json
waza --no-update-check tokens check --strict skills/example/SKILL.md
waza --no-update-check run skills/example/evals/eval.yaml
git diff --check
```

Inspect each entry in `.skills[]`. A successful check can still report
`.ready=false`. Review frontmatter, directory names, broken links, trigger
wording and token budgets. Move optional material to references. Include
Japanese prompts when they reflect actual use.

### 6.3. Validation Stages

- Changes under `skills/` or `.agents/skills/` trigger the pinned Waza from
  nix-overlay for both trees. Pre-commit and `nix flake check` use the same
  hooks. Command failures, strict token limits and failed offline evaluations
  block the check. Readiness and link findings can be advisory.
- The pre-commit hook runs ripgrep on release text for local paths,
  runtime IDs and cloud identifiers. It honors inline and next-line
  exceptions. GitLeaks and Betterleaks still scan for secrets. The old
  custom staged-file discovery and report mode are gone.
- CI runs `gh skill publish --dry-run` to check packaging. Home Manager
  consumes the local Skill tree directly. Neither step enforces the former
  custom check for a second frontmatter block later in a document.
  The 138-character description advisory and custom JSON readiness
  gate have also been retired.

### 6.4. Eval Suites

Every retained Skill has a deterministic trigger-accuracy eval at
`<skill-root>/<skill>/evals/eval.yaml` (mock executor, offline `trigger`
graders): positives are curated realistic prompts, negatives come from a
far-domain skill's prompt. The pre-commit hook runs the pinned Waza once per
Skill in both roots. A missing suite or empty task directory fails the check.
The same hook runs in `nix flake check`. For a failed prompt, check whether
the description still matches the intended task.

Deliberately deferred (needs a real model):

- `waza run --model ...` via the embedded Copilot CLI consumes Copilot
  premium requests; useful locally for behavioral evals, not wired into CI.
- `waza gate` regression gating becomes useful once stochastic real-model
  results exist; offline trigger runs are deterministic, so plain pass/fail
  is equivalent.
- `waza spec verify skills/<name> skills/<name>/evals/eval.yaml` reports
  which USE FOR phrases lack eval coverage; grow tasks toward full coverage.
- `waza adversarial --skill <name>` prompt-injection/scope packs need a live
  engine for real signal (`--engine mock` is plumbing smoke only).

When adding or renaming a skill, update its eval suite in the same change;
the suite is the enforced record of the skill's trigger surface.
