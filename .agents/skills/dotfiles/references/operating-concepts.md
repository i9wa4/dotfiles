# Dotfiles Operating Concepts

This repository manages the macOS Apple Silicon and Ubuntu 24.04
engineering environment with Nix. The checked-in configuration binds terminal,
editor, shell, Claude Code, Codex and tmux behavior to repeatable machine
profiles. The repo-local [dotfiles Skill](../SKILL.md) is its maintenance entry;
`.claude/skills/dotfiles` points to the same source for Claude Code. It is not
globally installed or loaded in unrelated repositories.

## 1. Source ownership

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
- `nix/home-manager/agents/shared/bash-commands-denied.nix` and the matching
  hook implement the shared Bash deny policy. Runtime-specific settings belong
  to `agents/claude/default.nix` and `agents/codex/default.nix`, with a stated
  reason for a product-only difference.
- `config/tmux/` owns visible pane titles and status. The pane title identifies
  a native PanePals role; filesystem hierarchy supports parent/child workspace
  routing. `config/vde/layout.yml` defines the main control plane. The
  selected PanePals configuration defines agent-team layouts and commands.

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
   a behavior. Explain cross-module changes and compatibility costs.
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
| Terminal title writes off  | `CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1`   | `tui.terminal_title=[]`                          | Aligned                            |
| Autocompact                | `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=70`     | Codex defaults                                   | Runtime-specific                   |
| Native terminal scrollback | `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN=1` | PanePals presets: `--no-alt-screen`              | Aligned through different settings |
| Git guidance               | `includeGitInstructions=false`           | PanePals `git-github-operations` Skill installed | Shared source of authority         |
| Ask-to-continue tool       | `AskUserQuestion` denied                 | No equivalent configured tool                    | Claude-only control                |

`nix/home-manager/agents/claude/default.nix`,
`nix/home-manager/agents/codex/default.nix` and the selected PanePals
configuration are the authoritative settings. Both clients receive local
MCP definitions from `shared/mcp-servers.nix`. Claude.ai account connections
and Codex Apps are separate from that local server list.

See [Harness](harness-guidance.md) and
[Command Approval Design](agent-command-approval-design.md).
