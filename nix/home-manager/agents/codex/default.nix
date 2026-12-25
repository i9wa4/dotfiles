# Codex CLI configuration module
# Codex CLI binary is installed from llm-agents in nix/home-manager/default.nix.
# ~/.codex/skills is managed by agent-skills.nix (symlink-tree)
# Runtime files (auth.json, etc.) live directly in ~/.codex/
{
  pkgs,
  lib,
  config,
  inputs,
  ...
}:
let
  homeDir = config.home.homeDirectory;
  ghqRoot = "${homeDir}/ghq";

  mcpServers = import ../shared/mcp-servers.nix {
    inherit
      pkgs
      inputs
      homeDir
      ;
  };

  # Drop the local autoApprove field and turn it into one per-tool "approve"
  # table for each listed tool. No server-wide default is set, so tools of
  # other servers are unchanged and keep Codex's default, annotation-based
  # approval.
  codexMcpServers = lib.mapAttrs (
    _: srv:
    (builtins.removeAttrs srv [ "autoApprove" ])
    // lib.optionalAttrs ((srv.autoApprove or [ ]) != [ ]) {
      tools = lib.genAttrs srv.autoApprove (_: {
        approval_mode = "approve";
      });
    }
  ) mcpServers;
  # Shared Bash deny surface includes aws sso login; see shared/bash-commands-denied.nix.
  deniedBash = import ../shared/bash-commands-denied.nix { inherit pkgs; };

  # Codex consumes runtime-agnostic shared scripts and generated Bash deny
  # patterns. The shared PreToolUse hook is the repo-owned command-deny
  # authority for Codex; filesystem and network boundaries remain Codex
  # sandbox/approval settings.
  # List each script explicitly; do not use wildcards, because this makes the
  # consumed hook surface reviewable in this file.
  codexScriptsDir = pkgs.runCommand "codex-scripts" { } ''
    mkdir -p $out
    ln -s ${../scripts}/pretooluse-deny-bash.sh $out/pretooluse-deny-bash.sh
    ln -s ${deniedBash.claudeCode.patternsFile} $out/deny-bash-patterns.sh
    ln -s ${deniedBash.claudeCode.lookupFile} $out/allowed-bash-commands.txt
  '';

  tomlFormat = pkgs.formats.toml { };
  jsonFormat = pkgs.formats.json { };

  codexHooks = {
    hooks = {
      PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = "$HOME/.codex/scripts/pretooluse-deny-bash.sh";
              statusMessage = "Checking Bash policy";
            }
          ];
        }
      ];
    };
  };

  hooksFile = jsonFormat.generate "codex-hooks.json" codexHooks;

  # Static config (everything except dynamic trusted projects).
  # Codex lightweight history and config controls are not the same as
  # interactive session rollout JSONL files under ~/.codex/sessions/**/*.jsonl.
  # The shared storage policy keeps lightweight history separate, retains about
  # 50 days of closed rollout JSONL by file age, excludes live open session
  # files, preserves the session data that ccusage codex reads directly, and
  # keeps ~/.codex/log/codex-tui.log outside that rollout-retention rule.
  codexConfig = {
    web_search = "live";

    analytics.enabled = false;
    feedback.enabled = false;

    features = {
      # Keeps the launch-time model and effort pins; stops /fast swapping
      # behavior mid-session.
      fast_mode = false;
    };

    # Cap on spawned-agent threads open at once in one session; the main thread
    # is not counted. When unset, Codex picks its own default. The docs state no
    # maximum, so 8 is the owner's choice, not a limit. Key reference:
    # https://learn.chatgpt.com/docs/config-file/config-reference
    agents.max_concurrent_threads_per_session = 8;

    # Every backlog command an agent runs uses the backlog folder in the home
    # directory, whatever repository the agent works in. Key reference:
    # https://learn.chatgpt.com/docs/config-file/config-reference
    shell_environment_policy.set.BACKLOG_CWD = "${homeDir}/backlog";

    # Apps stay off by default. Slack viewing is available to every Codex role
    # through this shared config; each read still asks for approval. Tool IDs
    # and readOnlyHint values were checked against the installed Slack 0.1.8
    # connector catalog in Codex 0.179.0 on 2026-12-23. New Slack tools stay
    # disabled until explicitly reviewed and added here.
    apps = {
      _default = {
        enabled = false;
        destructive_enabled = false;
        open_world_enabled = false;
      };

      "asdk_app_69a1d78e929881919bba0dbda1f6436d" = {
        enabled = true;
        default_tools_enabled = false;
        default_tools_approval_mode = "prompt";
        destructive_enabled = false;
        open_world_enabled = false;
        tools =
          lib.genAttrs
            [
              "slack.search_mentions"
              "slack.slack_get_reactions"
              "slack.slack_list_channel_members"
              "slack.slack_list_starred_items"
              "slack.slack_list_user_channels"
              "slack.slack_list_user_conversations"
              "slack.slack_list_user_groups"
              "slack.slack_list_workspaces"
              "slack.slack_read_canvas"
              "slack.slack_read_channel"
              "slack.slack_read_file"
              "slack.slack_read_list"
              "slack.slack_read_list_comments"
              "slack.slack_read_thread"
              "slack.slack_read_user_profile"
              "slack.slack_search_channels"
              "slack.slack_search_emojis"
              "slack.slack_search_public"
              "slack.slack_search_public_and_private"
              "slack.slack_search_users"
            ]
            (_: {
              enabled = true;
            });
      };
      gmail = {
        default_tools_approval_mode = "prompt";
      };
      google_calendar = {
        default_tools_approval_mode = "prompt";
      };
      google_drive = {
        default_tools_approval_mode = "prompt";
      };
    };

    mcp_servers = codexMcpServers;

    tui = {
      status_line = [
        "context-remaining"
        "model-with-reasoning"
        "permissions"
        "approval-mode"
        "codex-version"
      ];
      # Keep tmux pane_title reserved for role identity, not Codex TUI chrome.
      terminal_title = [ ];
    };
  };

  # Base config file in Nix store (used as template by activation script)
  baseConfigFile = tomlFormat.generate "codex-config-base.toml" codexConfig;
  managedConfigStart = "# BEGIN DOTFILES NIX MANAGED CODEX CONFIG";
  managedConfigEnd = "# END DOTFILES NIX MANAGED CODEX CONFIG";

  generateConfigScript = pkgs.writeShellApplication {
    name = "codex-generate-config";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.fd
      pkgs.python3
    ];
    text = builtins.readFile ../scripts/codex-generate-config.sh;
  };
in
{
  home.file = {
    # The selected PanePals contract is included in each complete POP archive.
    # Global dotfiles-authored Skills are installed from top-level skills/;
    # repository maintenance is discovered from .agents/skills/dotfiles.
    # AGENTS.md is the single authored notification bootstrap:
    # installed here for Codex and reused byte-for-byte
    # as ~/.claude/CLAUDE.md in claude/default.nix (no second hand-written
    # file). See shared/AGENTS.md.
    ".codex/AGENTS.md".source = ../shared/AGENTS.md;
    # Shared Bash command-deny policy is installed through .codex/scripts and
    # .codex/hooks.json, not duplicated into embedded Codex rules.
    # Hook scripts (Nix store, rebuild required to update)
    ".codex/scripts".source = codexScriptsDir;
    # Hooks config (Nix store, rebuild required to update)
    ".codex/hooks.json".source = hooksFile;
  };

  # Generate config.toml from Nix base config + dynamic trusted projects
  home.activation.generateCodexConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    CODEX_BASE_CONFIG="${baseConfigFile}" \
      CODEX_GENERATE_CONFIG_PY="${../scripts}/codex-generate-config.py" \
      CODEX_GHQ_ROOT="${ghqRoot}" \
      CODEX_MANAGED_START='${managedConfigStart}' \
      CODEX_MANAGED_END='${managedConfigEnd}' \
      CODEX_OUTPUT="${homeDir}/.codex/config.toml" \
      ${generateConfigScript}/bin/codex-generate-config
  '';

}
