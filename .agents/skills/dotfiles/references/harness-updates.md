# Harness updates: Claude Code and Codex CLI

Status: written on 2026-12-14 with Claude Code 2.1.346 and Codex CLI 0.177.3
installed. The last checked versions below are behind those; a catch-up review
is pending.

This file keeps one record of how far the configuration follows each tool. The
per-version history that the old tracking notes held stays in Git, at the parent
commit:
<https://github.com/i9wa4/dotfiles/tree/304ebb28e043fde4a68e3e4e638b3a7d24b94f37/.agents/skills/dotfiles/references>

`harness-version-gap` reads both "Last checked" lines. Keep their wording and
date format. Only advance these versions after a full review.

## 1. Claude Code

Last checked Claude Code version: v2.1.325 (2026-11-16)

Applied to the configuration up to that version:

- `language`: English.
- `includeGitInstructions = false`: the built-in Git instructions stay off.
- `CLAUDE_CODE_DISABLE_FAST_MODE`: fast mode stays off.
- `CLAUDE_CODE_DISABLE_AUTO_MEMORY`: automatic memory stays off.
- `CLAUDE_CODE_DISABLE_ADAPTIVE_THINKING`: adaptive thinking stays off.
- `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN` (v2.1.132): the conversation stays in
  the terminal's native scrollback.
- `AskUserQuestion` denied (v2.1.200): the tool does not auto-continue, so a
  question would stall a turn.
- `cleanupPeriodDays = 50`: Claude's own age-based cleanup bounds old state.
- `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` left unset on purpose; see the first
  pending item.

Pending:

- Set `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` only together with an explicit
  `allowedTools` set. Until then it stays unset.
- `worktree.baseRef: "head"` (v2.1.133): the default became `fresh`; revisit
  once the branch that new worktrees start from is confirmed.
- `DISABLE_UPDATES=1` (v2.1.118): stricter than `DISABLE_AUTOUPDATER`;
  reasonable for a fully Nix-managed install.
- `sandbox.network.deniedDomains` (v2.1.113): an opt-in domain deny-list.
- `settings.autoMode.hard_deny` (v2.1.136): only if auto mode is ever adopted.

## 2. Codex CLI

Targeted review of v0.179.0 (2026-12-20):

- Use Codex defaults for compaction and project document discovery. Remove the
  190,400-token threshold and the README.md and CONTRIBUTING.md fallbacks.
- Remove ignored top-level `command_attribution` and `network_access` keys.
- Only Lazygit Ctrl-G sets `approval_policy=never` for its read-only Codex run.

Last checked Codex CLI version: v0.167.1 (2026-11-16)

Applied to the configuration up to that version:

- `tui.terminal_title = []`: keeps the tmux pane title.
- `features.fast_mode = false`: Fast mode stays off (the feature defaults to
  enabled).
- Apps: all apps stay off and each connector's `default_tools_approval_mode` is
  `prompt`; the Slack entry exists with `enabled = false`.

Pending:

- Permission profiles in `config.toml` (v0.113.0): separate filesystem and
  network sandbox policies.
- `openai_base_url` override (v0.115.0): a custom API endpoint; no use today.
- `code_mode` experimental feature (v0.114.0): watch for stabilization.
- A handoff script at session stop (optional): only if multi-day resume becomes
  a regular workflow; it would be one shared script, not a second
  runtime-specific copy.

## 3. How to update

Read the release notes from the last checked version up to the installed one
(`claude --version`, `codex --version`):
<https://github.com/anthropics/claude-code/blob/main/CHANGELOG.md> and
<https://github.com/openai/codex/releases>. Apply what matters to the Nix
configuration in nix/home-manager/agents/claude/default.nix and
nix/home-manager/agents/codex/default.nix, with a short comment next to a
setting that needs its reason kept. Then change the "Last checked" line to the
installed version and today's date, and add one line under "Applied" or
"Pending" for each decision. Do not copy per-version history here; Git keeps it.

## 4. Decision ledger

Use this ledger when deciding whether a release feature belongs in the managed
harness. A status of Reviewed means the source considered a product change and
recorded no local migration; Pending remains an open choice. Removed / reviewed
includes obsolete controls and deliberate removals. A historical rejection and
later adoption are shown together. The source links point to the last complete
tracking notes at commit 304ebb28; they are evidence, not an instruction to
restore those files.

Coverage: 67 Claude Not Adopting bullets, 24 Claude Applied, 13 Claude Pending,
82 Claude candidate verdicts, 15 Codex Applied, 16 Codex Pending, and all 15
Codex Not Adopting bullets: 232 source occurrences represented by 215 rows.
Codex release catch-up bullets and chronological version notes are release
intake, not separate stable decisions. A compound bullet may name multiple
upstream changes; its row preserves that source verdict.

Three decisions that need their full conditions:
`CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` stays unset after enabling it forced default
permissions and unattended Bash exit 126; revisit with explicit allowedTools and
verified launch behavior. Codex role-based write enforcement is inactive until
pane-title mapping, write payload paths, and blocking behavior are validated.
Connector `default_tools_approval_mode` stays `prompt` because private reads
also need approval; changing to `writes` needs a privacy decision.

Source ambiguities to verify before future adoption: the Claude 2.1.277
AGENTS.md changelog and live docs contradicted each other at the source review;
the older Claude Read/Edit secret-path permission verdict was superseded
by #362; Codex apps were once allowed by default, while this PR head disables
them. The candidate checkboxes record completed review, not automatic adoption.

Each entry lists the setting, recorded reason, revisit condition, and evidence.
`—` means no trigger recorded.

### 4.1. Claude — Not adopted

- **showTurnDuration**; keep default (show duration); —; [C:9][00]
- **reducedMotionMode**; keep default (animations enabled); —; [C:10][01]
- **Keybindings customization**; use defaults; —; [C:11][02]
- **Completion status reporting**; no consumer for this output; —; [C:12][03]
- **plansDirectory**; not needed; —; [C:15][05]
- **mcpToolSearch**; setting does not exist; `ENABLE_TOOL_SEARCH` env is the
  only override mechanism. Current config sets `ENABLE_TOOL_SEARCH=auto` so
  Claude Code upfront-loads MCP tools while they fit the default threshold, then
  defers/searches only when the tool surface grows beyond that threshold.; when
  the tool surface grows beyond that threshold; [C:16][06]
- **background: true**; UI-level background for Claude Code's own Agent tool; no
  benefit for tmux-a2a-postman (OS-level parallelism); —; [C:20][07]
- **Managed settings (plist/Registry)**; enterprise MDM feature; solo Ubuntu
  user; —; [C:22][08]
- **InstructionsLoaded**; Observability hook cannot inject context; the managed
  Bash hook needs no instruction reload; —; [C:23][09]
- **CLAUDE_CODE_DISABLE_CRON**; cron scheduling useful for `/loop`; keep
  enabled; —; [C:26][0a]
- **autoMemoryDirectory**; auto-memory disabled via env; not applicable; —;
  [C:28][0b]
- **modelOverrides**; not using Bedrock/Vertex/Foundry custom IDs; —; [C:29][0c]
- **CLAUDE_CODE_SESSIONEND_HOOKS_TIMEOUT_MS**; no SessionEnd hooks configured;
  —; [C:30][0d]
- **sandbox.failIfUnavailable**; runs with --dangerously-skip-permissions; —;
  [C:32][0e]
- **CwdChanged**; no direnv workflow needed; —; [C:34][0f]
- **TaskCreated**; no workflow automation consumer; —; [C:35][0g]
- **initialPrompt**; not needed for current agents; —; [C:36][0h]
- **CLAUDE_STREAM_IDLE_TIMEOUT_MS**; default 90s is adequate; —; [C:37][0i]
- **allowedChannelPlugins**; not using channels; —; [C:38][0j]
- **managed-settings.d/**; solo user, not enterprise; —; [C:39][0k]
- **disableDeepLinkRegistration**; deep links are useful, keep enabled; —;
  [C:40][0l]
- **CLAUDE_CODE_DISABLE_NONSTREAMING_FALLBACK**; fallback is useful; —;
  [C:41][0m]
- **allowRead**; not configuring sandbox read restrictions; —; [C:42][0n]
- **CLAUDE_CODE_USE_MANTLE**; not using Amazon Bedrock via Mantle; —; [C:59][0p]
- **Default effort change to high (v2.1.94)**; applies only to API-key/
  Bedrock/Vertex/Foundry/Team/Enterprise; solo Pro/Max user not auto-affected,
  but this validates the adaptive-thinking decision above (Anthropic shipped
  high as the default for heavy users, aligning with the startup `/effort high`
  pattern already in use); —; [C:60][0q]
- **keep-coding-instructions**; no plugin output styles in use; —; [C:67][0t]
- **forceRemoteSettingsRefresh**; enterprise managed settings; solo user; —;
  [C:69][0u]
- **Bedrock interactive setup wizard (v2.1.92)**; not using Bedrock; —;
  [C:71][0v]
- **_meta["anthropic/maxResultSizeChars"]**; no large-result MCP needs
  currently; —; [C:72][0w]
- **disableSkillShellExecution**; many installed skills rely on inline shell
  execution (site2skill, running-dbt-commands, etc.; —; [C:74][0x]
- **Plugin `bin/` executables (v2.1.91)**; no plugins used; —; [C:77][0y]
- **/powerup**; user-invokable, no config; —; [C:78][0z]
- **CLAUDE_CODE_PLUGIN_KEEP_MARKETPLACE_ON_FAILURE**; no plugins; —; [C:79][10]
- **"defer"**; no headless `-p --resume` workflow currently; —; [C:80][11]
- **PermissionDenied**; auto mode classifier not in use (strict deny list
  handles permissions deterministically); —; [C:82][12]
- **MCP_CONNECTION_NONBLOCKING=true**; not running `-p` mode; —; [C:87][15]
- **CLAUDE_CODE_FORCE_SYNC_OUTPUT**; terminal auto-detection works for our
  Alacritty/tmux setup; only needed on Emacs `eat` and similar; —; [C:88][16]
- **CLAUDE_CODE_PACKAGE_MANAGER_AUTO_UPDATE**; claude-code binary is Nix-managed
  via `inputs.llm-agents`; package-manager auto-update would fight the flake
  pin; —; [C:90][17]
- **CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY**; using direct Anthropic, no
  gateway; —; [C:93][18]
- **--plugin-url <url>**; no plugins in use; —; [C:95][19]
- **skillOverrides**; all skills are intentionally installed via
  `shared/agent-skills.nix`; —; [C:96][1a]
- **themes**; not authoring plugins; —; [C:98][1b]
- **PowerShell tool features**; Linux host does not use PowerShell features; If
  PowerShell becomes a managed runtime; [C:100][1c]
- **CLAUDE_CODE_PLUGIN_PREFER_HTTPS**; no plugins; —; [C:103][1d]
- **ANTHROPIC_WORKSPACE_ID**; not using workload identity federation; —;
  [C:104][1e]
- **CLAUDE_CODE_ENABLE_FEEDBACK_SURVEY_FOR_OTEL**; feedback survey already
  disabled globally via `CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1`; —; [C:108][1h]
- **sandbox.bwrapPath**; default bubblewrap/socat from nixpkgs are on PATH; —;
  [C:112][1k]
- **parentSettingsBehavior**; solo-user, no SDK `managedSettings` tier; —;
  [C:114][1l]
- **claude project purge**; one-shot CLI; no config to adopt, remember as a
  manual cleanup command; —; [C:120][1q]
- **enforceAvailableModels**; enterprise/org policy surfaces; solo local config
  does not manage them.; —; [C:145][29]
- **Fast mode**; Disabled to keep effort and model selection fixed; If a fast
  mode works with the pinned effort and model; [C:58][2j]
- **CLAUDE_CODE_DISABLE_AUTO_MEMORY**; Automatic memory is disabled by
  CLAUDE_CODE_DISABLE_AUTO_MEMORY=1; If managed memory policy changes;
  [C:67][2k]
- **CLAUDE_CODE_SUBPROCESS_ENV_SCRUB**; Leave unset: enabling it forced default
  permission mode and unattended Bash exited 126; unset does not force that
  mode; After explicit allowedTools and launch-path tests; [C:82][2p]
- **CLAUDE_CODE_ENABLE_TELEMETRY**; `CLAUDE_CODE_ENABLE_TELEMETRY` was left
  unset on 2026-09-19 after previously being explicitly `"false"`; upstream
  defaults telemetry off unless explicitly set to `"1"`; If telemetry is
  deliberately enabled by setting the flag to 1; [C:113][2q]

### 4.2. Claude — Removed / reviewed

- **CLAUDE_BASH_NO_LOGIN**; obsolete since v2.1.51; shell snapshots skip login
  automatically; If shell snapshot behavior changes; [C:13][04]
- **runtime-root persona prompt**; The full runtime-root persona/scope prompt
  was removed; persona and scope now flow through
  `tmux-a2a-postman help config`.; —; [C:33][2a]
- **Permission deny rules migrated**; deprecated `:*` to modern `*` syntax; —;
  [C:56][2i]
- **CLAUDE_CODE_ENABLE_TASKS**; removed (tasks enabled by default); —;
  [C:71][2l]
- **CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC**; enables Remote Control and
  feature flag refresh (v2.1.51+); —; [C:73][2m]
- **v2.1.210 permission path-rule review**; Sensitive write denies moved to
  supported Edit and path rule syntax; —; [C:154][2z]
- **PostToolUse updatedToolOutput**; Prior observe.sh consumer was removed in
  April 2026; If a new consumer is designed; [C:194][3c]
- **PreCompact blocking**; Prior precompact-save.sh consumer was removed in
  April 2026; If a new compaction hook is designed; [C:196][3d]
- **duration_ms**; Prior observe.sh consumer was removed in April 2026; If a new
  timing consumer is designed; [C:198][3e]
- **Status line** shows remaining context, model, effort and version from
  stdin. Event-driven updates need no `refreshInterval` [C:208][3j].
- **Left arrow**: `leftArrowOpensAgents = false` in global config keeps an
  empty prompt from opening agent view. Attached sessions can still detach.
- **Permission path-rule warnings (v2.1.210)**; config change applied.
  `Write(path)`, `NotebookEdit(path)`, and `Glob(path)` permission rules now
  warn at startup;; —; [C:362][4e]
- **TaskOutput tool and settings**; `taskOutputMaxChars`
  setting/`TASK_MAX_OUTPUT_LENGTH` env var (mid-range). No local config change:
  neither is set anywhere in `nix/home-manager/agents/`.; —; [C:428][4q]
- **subagent cap / teammate model / ultraplan removals**; Removed the
  200-subagent-per-session spawn cap; removed "Default teammate model" from
  `/config`;; —; [C:431][4r]

### 4.3. Claude — Superseded by adopted setting

- **Superseded adaptive-thinking decision**; Earlier review left the flag unset;
  current config sets it to 1; —; [C:44][0o]

### 4.4. Claude — Not adopted; Pending

- **hookSpecificOutput.sessionTitle**; dynamic session/tmux pane title per
  prompt; —; [C:65][0r] [C:184][0s]
- **CLAUDE_CODE_NO_FLICKER**; flicker-free alt-screen rendering; revisit if
  rendering glitches observed; revisit if rendering glitches observed;
  [C:84][13] [C:186][14]
- **terminalSequence**; Hooks can emit notifications and terminal signals
  without a controlling session; If headless notification delivery is needed;
  [C:106][1f] [C:234][1g]
- **settings.autoMode.hard_deny**; Classifier hard deny is unused because auto
  mode is off; If auto mode is adopted; [C:110][1i] [C:238][1j]
- **worktree.bgIsolation: "none"**; The repo already uses dedicated worktrees;
  If background worktree isolation causes a measured issue; [C:118][1o]
  [C:221][1p]
- **sandbox.credentials**; Credential isolation belongs to a deliberate sandbox
  design; After the sandbox design is approved and tested; [C:122][1r]
  [C:277][1s]
- **autoMode.classifyAllShell**; Classifier rules are unused with the current
  deterministic Bash deny policy; If the harness moves to classifier backed auto
  mode; [C:125][1t] [C:281][1u]
- **OTEL_LOG_ASSISTANT_RESPONSES**; Telemetry and prompt logging are disabled;
  If response content logging is explicitly wanted; [C:127][1v] [C:302][1w]
- **respondToBashCommands: false**; Keep default follow-up after interactive
  Bash commands; If users report unwanted replies; [C:131][1x] [C:296][1y]
- **Tool(param:value)**; Parameterized tool restrictions have no current role
  policy use; If a parameter level policy is needed; [C:134][1z] [C:284][20]
- **fallbackModel**; Current launchers choose a model explicitly; If primary
  model outages need managed fallback; [C:136][21] [C:287][22]
- **--safe-mode**; useful manual troubleshooting path for bad hooks, skills,
  MCP, or plugins; no config change.; —; [C:138][23] [C:290][24]
- **disableBundledSkills**; Bundled skills have no measured collision or context
  cost; If a collision or measurable cost appears; [C:140][25] [C:293][26]
- **CLAUDE_CODE_DISABLE_MOUSE_CLICKS**; UI preference only; do not encode
  without a measured terminal problem.; —; [C:143][27] [C:299][28]

### 4.5. Claude — Not adopted; Removed / reviewed

- **CLAUDE_CODE_OPUS_4_6_FAST_MODE_OVERRIDE**; already irrelevant because fast
  mode is hard-disabled.; —; [C:116][1m] [C:304][1n]

### 4.6. Claude — Adopted

- **Skills installed through `shared/agent-skills.nix`**; Managed skills share
  one Nix source; If skill ownership changes; [C:39][2b]
- **Reviewer guidance is owned by Postman `subagent-review`**; runtime model
  defaults are inherited; —; [C:41][2c]
- **Commands split into commands/ directory**; Commands have a dedicated
  directory; If command layout changes; [C:44][2d]
- **Reference links moved to skills**; Skill references own the documentation
  links; If reference ownership changes; [C:46][2e]
- **language**; set to "English"; —; [C:48][2f]
- **ENABLE_TOOL_SEARCH = "auto"**; Threshold mode loads a small MCP surface
  upfront and searches as it grows; once the MCP tool surface exceeds the
  default threshold; [C:50][2g]
- **Permission system reviewed**; sandbox bypass fix confirmed (v2.1.34); —;
  [C:54][2h]
- **CLAUDE_AUTOCOMPACT_PCT_OVERRIDE = "70"**; autocompact at 70% context usage;
  —; [C:76][2n]
- **includeGitInstructions**; Built-in Git instructions are off; the Git
  operations skill owns guidance; —; [C:79][2o]
- **showThinkingSummaries**; explicit opt-in required after v2.1.89 default
  change (thinking summaries no longer generated by default in interactive
  sessions); —; [C:117][2r]
- **CLAUDE_CODE_DISABLE_ADAPTIVE_THINKING**; adaptive thinking OFF; effort stays
  pinned at the launch value (currently `--effort xhigh`).; —; [C:121][2s]
- **AskUserQuestion**; v2.1.200 changed these dialogs to no longer auto-continue
  by default, so a question in a headless or `tmux-a2a-postman` pane stalls the
  turn indefinitely with no human to answer.; —; [C:140][2x]
- **v2.1.207 permission-mode review**; Launcher supplies both bypass and allow
  flags after upstream permission change; If upstream bypass gating changes;
  [C:148][2y]
- **cleanupPeriodDays**; `cleanupPeriodDays = 50` in current Claude config also
  covers task cache, `shell-snapshots/`, and `backups/`; If the retention period
  or cleanup scope changes; [C:210][3k] [Nix:63][3l]

### 4.7. Claude — Reviewed

- **v2.1.195 catch-up review**; no local config migration needed. Current Claude
  hooks use only `Bash`, so the v2.1.195 hyphenated hook matcher exact-match fix
  does not affect this repo.; unless a measured harness need appears;
  [C:128][2t]
- **Variable assignment permission bypass fix**; `FOO=bar somecmd` style
  invocations are now correctly subject to deny rules. No config change needed;;
  —; [C:263][3x]
- **Managed sandbox fallthrough fix**; Upstream fix applies managed sandbox
  constraints across settings tiers; If managed settings are deployed here;
  [C:267][3y]
- **Hyphenated hook matcher exact matching (v2.1.195)**; No migration: managed
  hooks match Bash only; —; [C:274][3z]
- **/code-review**; user-invoked commands only; no harness config.; —;
  [C:306][40]
- **Background-agent, worktree, MCP, plugin, skill hot-reload,**; mostly product
  reliability. Current harness should benefit automatically; no source change.;
  —; [C:309][41]
- **AskUserQuestion no longer auto-continues by default (v2.1.200)**; acted on:
  denied the tool via `permissions.deny` (see §1.1) because headless postman
  panes have no human to answer.; —; [C:315][42]
- **tmux 3.4+ synchronized-output flicker fix (v2.1.200)**; automatic, no
  config; complements the alt-screen scrollback change for tmux-first use.; —;
  [C:320][43]
- **Subagents background-by-default**; matches current usage, no config.
  `/dataviz` ships as a bundled skill.; —; [C:328][46]
- **claude mcp list**; beneficial automatically; no config.; —; [C:330][47]
- **Skill re-invocation context deduplication**; product fix; benefits sessions
  automatically.; —; [C:332][48]
- **Bypass permission mode default check (v2.1.207)**; config change applied.
  `--allow-dangerously-skip-permissions` must accompany
  `--dangerously-skip-permissions` in launcher commands;; —; [C:342][4a]
- **Plugin `${user_config.*}` shell-form rejection (v2.1.207)**; no local
  migration. Repo search found no plugin hook, monitor, MCP `headersHelper`, or
  `pluginConfigs` usage of `user_config`.; —; [C:353][4c]
- **Background agent and MCP reliability fixes**; product reliability; current
  harness should benefit automatically with no source change.; —; [C:356][4d]
- **Hook callback timeout no longer reported as user rejection**; product
  reliability for unattended panes; no config change.; —; [C:367][4f]
- **Worktree-isolated subagents no longer run git-mutating**; product
  reliability, complements this repo's dedicated-worktree workflow.; —;
  [C:369][4g]
- **Background-agent attach, memory, MCP refresh, terminal**; product
  reliability; current harness benefits automatically with no source change.; —;
  [C:378][4k]
- **Claude Opus 5 default, dynamic-workflow sizing,**; no managed setting
  change. Launchers retain their explicit model/effort choices and the postman
  topology remains the authority for orchestration.; —; [C:384][4l]
- **DirectoryAdded**; no new hook. The existing role policy is tied to tmux pane
  identity and tool use, not directory registration.; —; [C:389][4m]
- **2.1.220 bug-fix-only release**; no source migration.; —; [C:397][4o]
- **AGENTS.md fallback support**; Changelog and official docs conflicted on
  fallback behavior; After upstream behavior is verified; [C:410][4p]
- **release range: no further config migration**; No other breaking entry in the
  reviewed range affected managed settings; —; [C:440][4t]
- **Opus family alias**; Launcher uses the Opus family alias, so the new default
  applies automatically; If a fixed model version is required; [C:451][4u]
- **dangerous rm timeout**; Upstream prompts for dangerous rm with command
  substitution even in bypass mode; If this blocks an authorized unattended
  command; [C:456][4v]
- **MCP connector handshake fix**; Upstream MCP handshake repair needs no local
  migration; If connector tool discovery still fails; [C:461][4w]
- **dangerous rm bypass prompts**; Upstream retains dangerous rm prompts for
  redirected output; If this blocks an authorized unattended command;
  [C:465][4x]
- **1M context / 70% autocompact**; 70% compaction threshold scales with the
  active context window; If 1M context changes observed compaction behavior;
  [C:473][4y]
- **idle compaction default**; Upstream idle compaction applies automatically
  above 200K tokens; If it disrupts prompt caching or resume; [C:482][50]
- **v2.1.316 deprecates fast mode on Opus 4.8**; Fast mode is already disabled
  in managed settings; If fast mode policy changes; [C:496][52]
- **background MCP tasks**; Upstream backgrounds MCP tasks by default; no local
  migration; If asynchronous calls affect the harness; [C:499][53]
- **MCP expired-token sign-in**; Upstream reauth prompt needs no local
  migration; If headless calls stall on expired tokens; [C:510][55]
- **sandboxed Bash permission default**; Bypass panes do not use the affected
  sandboxed Bash default; If sandboxed Bash is adopted; [C:514][56]

### 4.8. Claude — Adopted; Reviewed

- **CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN**; adopted (see §1.1).; —; [C:134][2u]
  [C:241][2v] [C:318][2w]

### 4.9. Claude — Pending

- **Re-enable `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB` together**; Previously caused
  unattended Bash exit 126; With explicit allowedTools and verified launch
  behavior; [C:163][30]
- **TeammateIdle/TaskCompleted hooks**; for future agent workflow automation; —;
  [C:168][31]
- **Agent memory frontmatter**; `memory: user/project/local` for stateful
  agents; —; [C:169][32]
- **Task(agent_type) restrictions**; enhanced security for subagent spawning; —;
  [C:171][33]
- **WorktreeCreate/WorktreeRemove hooks**; custom VCS setup/teardown for
  worktree isolation (v2.1.50); —; [C:172][34]
- **ConfigChange hook**; security auditing of settings changes (v2.1.49); —;
  [C:174][35]
- **isolation: worktree**; isolated git worktree per agent (v2.1.49, v2.1.50);
  —; [C:175][36]
- **PostCompact hook**; archive/analyze compaction summaries; has
  `compact_summary` field (v2.1.76); —; [C:177][37]
- **Elicitation/ElicitationResult hooks**; intercept MCP server structured input
  requests (v2.1.76); —; [C:179][38]
- **Conditional `if` field for hooks**; reduce process spawning overhead with
  permission rule syntax filtering (v2.1.85); —; [C:181][39]
- **StopFailure hook**; log API errors (rate limit, auth failure) (v2.1.78); —;
  [C:183][3a]
- **alwaysLoad: true**; bypass default tool-search deferral for
  frequently-called servers; pick based on per-session call frequency, not
  server count; —; [C:191][3b]
- **DISABLE_UPDATES**; stricter than `DISABLE_AUTOUPDATER`; blocks manual
  `claude update` too. Reasonable for fully Nix-managed installs; —; [C:200][3f]
- **prUrlTemplate**; footer PR badge target; only useful for non-github
  code-review hosts; —; [C:202][3g]
- **CLAUDE_CODE_HIDE_CWD**; hide cwd in startup logo (cosmetic); —; [C:204][3h]
- **sandbox.network.deniedDomains**; opt-in domain deny-list even when broader
  allow wildcards apply; when broader allow wildcards apply; [C:206][3i]
- **worktree.baseRef: "head"**; Default fresh base may omit local commits; After
  verifying branch origin for new worktrees; [C:216][3m]
- **Hook `args: string[]` exec form (v2.1.139)**; Direct argv execution avoids
  shell quoting; existing hook arguments need audit; once we audit each script's
  argv expectations; [C:224][3n]
- **Hook `continueOnBlock: true` on PostToolUse (v2.1.139)**; feed the hook's
  rejection back to Claude and continue the turn. Useful for a future file-edit
  hook if we ever want soft "warn-and-redo" semantics instead of hard deny; —;
  [C:228][3o]
- **CLAUDE_CODE_STOP_HOOK_BLOCK_CAP**; bounds runaway Stop hooks at 8
  consecutive blocks. We have no Stop hooks yet; track for future; —;
  [C:232][3p]
- **CLAUDE_CODE_SESSION_ID**; enables session-aware Bash scripts. No current
  consumer in `scripts/`; flag for future hook design; —; [C:245][3q]
- **$CLAUDE_EFFORT**; hooks can branch on current effort level. Possible use:
  conditional deny patterns at low effort; —; [C:248][3r]
- **MCP stdio servers now receive `CLAUDE_PROJECT_DIR` (v2.1.139)**; matches
  hook env; review `shared/mcp-servers.nix` once any server needs the cwd; once
  any server needs the cwd; [C:251][3s]
- **Skill(name *)**; informational; current deny list does not use Skill()
  patterns; —; [C:254][3t]
- **/goal**; completion-condition driven, multi-turn. User-invokable, no config;
  flag for role-policy awareness; —; [C:256][3u]
- **claude agents --json**; script-friendly session list for tmux statusline /
  postman dashboards. Possible integration with our postman session operator; —;
  [C:258][3v]
- **Stop/SubagentStop hook input**; useful if we ever wire up Stop hooks; —;
  [C:261][3w]
- **"default" permission mode renamed to "Manual" (v2.1.200)**; informational.
  `default` / `"defaultMode": "manual"` both still accepted; this repo runs
  bypass permissions, so no config change.; —; [C:322][44]
- **Claude Sonnet 5 is now the default model (v2.1.197)**; informational;
  launchers select `sonnet` or `opus[1m]` explicitly, so the runtime default
  does not apply to those panes.; —; [C:325][45]
- **/review**; User command needs role policy review if adopted; —; [C:334][49]
- **Auto mode availability and `autoMode` scope changes (v2.1.207)**; Auto mode
  is unused; its availability and settings scope changed upstream; —;
  [C:346][4b]
- **axScreenReader**; accessibility opt-in only; no default config.; —;
  [C:372][4h]
- **vimInsertModeRemaps**; personal editor preference; no shared harness
  config.; —; [C:374][4i]
- **CLAUDE_CODE_PROCESS_WRAPPER**; corporate launcher support; not needed for
  this solo Nix-managed install.; —; [C:376][4j]
- **sandbox.network.strictAllowlist**; defer. It is a useful sandbox control,
  but these headless panes deliberately use bypass permissions and have no
  reviewed end-to-end sandbox policy yet.; —; [C:391][4n]
- **sandbox.excludedCommands**; no local config uses `sandbox.excludedCommands`
  today, consistent with the deferred sandbox posture noted in §1.; —;
  [C:435][4s]
- **v2.1.295 adds hook `onFailure: "block"`**; Could make hook failures blanket
  tool denials; After the shared Bash deny hook has a tested failure contract;
  [C:478][4z]
- **v2.1.314 adds `permissions.blockWritesOutsideWorkingDirectories`**; This
  workflow writes to issue worktrees and external task records; After all
  required write locations are mapped; [C:491][51]
- **permissions.denyInsteadOfPrompting**; Bypass panes already deny
  AskUserQuestion; other prompt behavior is untested; After a headless
  permission stall is demonstrated; [C:505][54]

### 4.10. Codex — Adopted

- **config.toml**; `config.toml` is generated at Home Manager activation from
  the Nix base plus discovered trusted projects;; —; [X:194][57]
- **Separate minimal/allowlisted Codex skills bundle materialized**; by
  `nix/home-manager/agents/shared/agent-skills.nix`; Codex does not symlink or
  consume Claude's full active skill set; —; [X:205][59]
- **Shared Bash command-deny policy enforced through the Codex**; `PreToolUse`
  matcher=`Bash`; `default.rules` is not generated for the shared deny set.; —;
  [X:208][5a]
- **Shared Bash deny patterns**; Codex CLI hooks (`bash-commands-denied.nix`
  SSOT; both runtimes consume).; —; [X:218][5c]
- **Shared Bash deny script**; patterns: `pretooluse-deny-bash.sh` (no runtime
  prefix) is invoked by both Claude and Codex.; —; [X:220][5d]
- **Shared Bash deny repair guidance**; repair guidance for both Claude Code and
  Codex CLI; —; [X:226][5e]
- **Compaction** uses Codex defaults. Previous fixed threshold: [X:228][5f]
- **tui.terminal_title = []**; `tui.terminal_title = []` prevents Codex title
  writes, reserving the tmux pane title for role identity (v0.117.0); If role
  identity moves away from pane titles; [X:231][5g]
- **codexScriptsDir**; `codexScriptsDir` switched from `codex-*` glob to
  explicit `ln` list (commit `5fb7e44a`). The old glob would have expanded to
  literal `codex-*` after consolidation and failed the `runCommand` build.; —;
  [X:233][5h]
- **features.fast_mode**; Codex v0.135.0 exposed stable `fast_mode` and enabled
  it by default; managed `false` prevents `/fast` from changing launch-pinned
  model and reasoning effort mid-session; If Fast mode can preserve the
  launch-pinned model and effort; [X:241][5j]
- **Context7 MCP disabled**; superseded by #580, which removes Context7 Skill
  and CLI management. Local MCP registrations remain empty.; —; [X:270][5n]
- **Plan mode (`/plan`)**; now stable and enabled by default (v0.94.0); —;
  [X:273][5o]
- **Attribution** is no longer configured. v0.179.0 ignores the previous
  setting [X:274][5p]
- **Subagent support**; multi-agent feature stabilized (v0.115.0); reviewer
  guidance is owned by Postman `subagent-review` and uses active runtime
  defaults; —; [X:286][5u]
- **Status line permission/approval indicators**; adopted after v0.131.0 added
  native TUI status items; generated `config.toml` now renders `permissions` and
  `approval-mode` next to model/context/version so `--yolo` and sandbox state
  stay visible in every pane.; —; [X:297][5x]

### 4.11. Codex — Removed / reviewed

- **runtime-root persona prompt**; The full runtime-root persona/scope prompt
  was removed; persona and scope now flow through
  `tmux-a2a-postman help config`.; —; [X:197][58]
- **Home-level Codex hooks reduced to the load-bearing set:**; see commit
  `6add5abb`. Removed 2026-09-05 by user request: UserPromptSubmit context
  injection and write-tool payload observation.; —; [X:211][5b]
- **features.apps: prior false override**; Removed `features.apps = false` on
  2026-05-31 to allow Codex Apps by default again. It had been added 2026-05-03
  after observing `codex_apps` MCP startup hangs in tmux panes;; only if that
  hang returns as a measured first-display blocker; [X:237][5i]
- **Removed redundant Codex feature overrides on 2026-05-31 after**; local Codex
  v0.135.0 confirmed `features.hooks` and `features.multi_agent` default to
  enabled.; —; [X:246][5k]
- **features.apps / apps.enabled overrides**; Explicit app enable flags were
  removed after upstream defaulted them on; this PR disables managed apps; If
  app enable policy changes; [X:250][5l]
- **PostToolUse Bash feedback heuristics**; the `codex-posttooluse-review.sh`
  decorator that this would have extended was removed 2026-04-29 (commit
  `6add5abb`).; —; [X:276][5q]
- **CLAUDE_CODE_DISABLE_CRON**; N/A for Codex CLI; —; [X:319][65]
- **approval_policy: on-failure**; deprecated (v0.102.0); not used in config; —;
  [X:320][66]
- **PostToolUse Bash hook**; the previous `codex-posttooluse-review.sh` feedback
  decorator was removed 2026-04-29 (commit `6add5abb`);; unless a load-bearing
  case appears; [X:334][69]

### 4.12. Codex — Pending

- **Create prompts/ symlink to `../claude/commands/` if needed**; No current
  Codex prompt-symlink consumer; If shared command prompts are needed;
  [X:269][5m]
- **code_mode**; isolated coding workflow; watch for stabilization (v0.114.0);
  —; [X:280][5r]
- **Disable bundled system skills config switch**; useful if custom skills
  suffice for leaner sessions (v0.114.0); —; [X:282][5s]
- **Permission profile config language**; split filesystem/network sandbox
  policies for finer control in config.toml (v0.113.0); —; [X:284][5t]
- **openai_base_url**; custom API endpoint (v0.115.0); —; [X:301][5y]
- **Smart Approvals guardian**; route review requests through guardian subagent
  for reduced approval friction (v0.115.0); —; [X:302][5z]
- **codex exec resume --output-schema**; useful for future structured
  automation, but no current tmux-a2a-postman consumer needs resumed
  non-interactive JSON output.; —; [X:304][60]
- **Codex Stop handoff script**; Saved handoff snapshots were rarely actionable;
  If multi-day Codex resume becomes routine; [X:307][61]

### 4.13. Codex — Reviewed

- **Runtime smoke test (2026-09-05)**; Ephemeral read-only Codex and Claude
  smoke runs passed; —; [X:289][5v]
- **Multi-agent V2 role configuration reviewed at v0.145.0**; Reviewer prompts
  inherit model and effort; no global agents table needed; If role defaults
  become necessary; [X:294][5w]

### 4.14. Codex — Not adopted

- **personality**; keep default ("friendly"); no benefit from changing; —;
  [X:316][62]
- **log_dir**; default log location is fine; —; [X:317][63]
- **tui.notifications_method**; keep default; —; [X:318][64]
- **role-based write enforcement**; Codex preserves pane titles, but no active
  write-side enforcement hook or validated role-to-title identity mapping exists
  after the 2026-09-05 hook reduction.; After validating role-to-title mapping,
  write-path payloads, and deny/blocking behavior; [X:321][67]
- **permissionDecision: "ask"**; `permissionDecision: "ask"` is not a supported
  `PreToolUse` outcome. The current Codex manual documents JSON-argument
  inspection plus call blocking and rewriting, but this repo has not used or
  locally validated allow decisions, input rewrites, or additional context as a
  role-enforcement mechanism.; —; [X:328][68]
- **AfterToolUse**; superseded by documented hooks engine; —; [X:338][6a]
- **smart_approvals**; keep default behavior (v0.93.0); —; [X:339][6b]
- **Plugin marketplace/share workflow**; Managed skills and agents come from
  Nix, not a plugin marketplace; —; [X:340][6c]
- **connector approval mode: writes**; Private connector reads also require
  approval, so prompt remains the managed mode; After a privacy decision permits
  automatic reads; [X:343][6d]
- **Python SDK package/auth/turn APIs**; useful for app-server automation, but
  no local harness script currently imports `openai_codex`; —; [X:347][6e]
- **remote-control**; no current daemon-managed remote executor workflow; keep
  local tmux-pane orchestration as the active surface; —; [X:349][6f]
- **profile-v2**; generated Codex config remains the single managed base plus
  preserved project trust/hook state; —; [X:351][6g]

### 4.15. Evidence links

[00]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L9
[01]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L10
[02]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L11
[03]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L12
[04]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L13
[05]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L15
[06]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L16
[07]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L20
[08]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L22
[09]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L23
[0a]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L26
[0b]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L28
[0c]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L29
[0d]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L30
[0e]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L32
[0f]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L34
[0g]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L35
[0h]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L36
[0i]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L37
[0j]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L38
[0k]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L39
[0l]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L40
[0m]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L41
[0n]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L42
[0o]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L44
[0p]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L59
[0q]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L60
[0r]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L65
[0s]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L184
[0t]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L67
[0u]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L69
[0v]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L71
[0w]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L72
[0x]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L74
[0y]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L77
[0z]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L78
[10]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L79
[11]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L80
[12]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L82
[13]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L84
[14]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L186
[15]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L87
[16]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L88
[17]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L90
[18]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L93
[19]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L95
[1a]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L96
[1b]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L98
[1c]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L100
[1d]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L103
[1e]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L104
[1f]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L106
[1g]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L234
[1h]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L108
[1i]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L110
[1j]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L238
[1k]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L112
[1l]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L114
[1m]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L116
[1n]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L304
[1o]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L118
[1p]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L221
[1q]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L120
[1r]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L122
[1s]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L277
[1t]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L125
[1u]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L281
[1v]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L127
[1w]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L302
[1x]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L131
[1y]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L296
[1z]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L134
[20]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L284
[21]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L136
[22]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L287
[23]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L138
[24]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L290
[25]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L140
[26]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L293
[27]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L143
[28]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L299
[29]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-changelog-tracking.md#L145
[2a]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L33
[2b]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L39
[2c]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L41
[2d]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L44
[2e]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L46
[2f]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L48
[2g]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L50
[2h]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L54
[2i]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L56
[2j]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L58
[2k]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L67
[2l]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L71
[2m]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L73
[2n]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L76
[2o]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L79
[2p]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L82
[2q]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L113
[2r]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L117
[2s]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L121
[2t]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L128
[2u]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L134
[2v]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L241
[2w]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L318
[2x]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L140
[2y]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L148
[2z]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L154
[30]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L163
[31]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L168
[32]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L169
[33]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L171
[34]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L172
[35]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L174
[36]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L175
[37]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L177
[38]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L179
[39]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L181
[3a]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L183
[3b]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L191
[3c]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L194
[3d]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L196
[3e]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L198
[3f]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L200
[3g]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L202
[3h]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L204
[3i]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L206
[3j]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L208
[3k]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L210
[3l]: https://github.com/i9wa4/dotfiles/blob/472465da56835a460ffd04d34bfde3a02f89c448/nix/home-manager/agents/claude/default.nix#L63
[3m]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L216
[3n]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L224
[3o]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L228
[3p]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L232
[3q]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L245
[3r]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L248
[3s]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L251
[3t]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L254
[3u]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L256
[3v]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L258
[3w]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L261
[3x]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L263
[3y]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L267
[3z]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L274
[40]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L306
[41]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L309
[42]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L315
[43]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L320
[44]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L322
[45]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L325
[46]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L328
[47]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L330
[48]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L332
[49]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L334
[4a]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L342
[4b]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L346
[4c]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L353
[4d]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L356
[4e]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L362
[4f]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L367
[4g]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L369
[4h]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L372
[4i]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L374
[4j]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L376
[4k]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L378
[4l]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L384
[4m]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L389
[4n]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L391
[4o]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L397
[4p]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L410
[4q]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L428
[4r]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L431
[4s]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L435
[4t]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L440
[4u]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L451
[4v]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L456
[4w]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L461
[4x]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L465
[4y]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L473
[4z]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L478
[50]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L482
[51]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L491
[52]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L496
[53]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L499
[54]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L505
[55]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L510
[56]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/claude-optimization-tracking.md#L514
[57]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L194
[58]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L197
[59]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L205
[5a]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L208
[5b]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L211
[5c]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L218
[5d]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L220
[5e]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L226
[5f]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L228
[5g]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L231
[5h]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L233
[5i]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L237
[5j]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L241
[5k]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L246
[5l]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L250
[5m]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L269
[5n]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L270
[5o]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L273
[5p]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L274
[5q]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L276
[5r]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L280
[5s]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L282
[5t]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L284
[5u]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L286
[5v]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L289
[5w]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L294
[5x]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L297
[5y]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L301
[5z]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L302
[60]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L304
[61]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L307
[62]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L316
[63]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L317
[64]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L318
[65]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L319
[66]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L320
[67]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L321
[68]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L328
[69]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L334
[6a]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L338
[6b]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L339
[6c]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L340
[6d]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L343
[6e]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L347
[6f]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L349
[6g]: https://github.com/i9wa4/dotfiles/blob/304ebb28/.agents/skills/dotfiles/references/codex-optimization-tracking.md#L351
