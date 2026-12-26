# Claude Code configuration module
# Claude Code binary is installed from llm-agents in nix/home-manager/default.nix.
# ~/.claude/skills is managed by agent-skills.nix (symlink-tree)
# Runtime files (projects/, todos/, etc.) live directly in ~/.claude/
{
  pkgs,
  inputs,
  lib,
  config,
  ...
}:
let
  mcpServers = import ../shared/mcp-servers.nix {
    inherit
      pkgs
      inputs
      ;
    homeDir = config.home.homeDirectory;
  };
  # Shared Bash deny surface includes aws sso login; see shared/bash-commands-denied.nix.
  deniedBash = import ../shared/bash-commands-denied.nix { inherit pkgs; };

  # Generated patterns file name (change here to relocate)
  bashDenyPatternsName = "deny-bash-patterns.sh";

  # Merge repo scripts + generated patterns file into a single directory
  scriptsDir = pkgs.runCommand "claude-scripts" { } ''
    mkdir -p $out
    for f in ${../scripts}/*; do
      ln -s "$f" "$out/$(basename "$f")"
    done
    ln -s ${deniedBash.claudeCode.patternsFile} $out/${bashDenyPatternsName}
    ln -s ${deniedBash.claudeCode.lookupFile} $out/allowed-bash-commands.txt
  '';

  # Transform MCP servers for claude mcp add-json (add type, drop the local
  # autoApprove field, filter empty attrs)
  mcpServerConfigs = builtins.mapAttrs (
    _: srv:
    {
      type = "stdio";
    }
    // (lib.filterAttrs (n: v: n != "autoApprove" && v != null && v != [ ] && v != { }) srv)
  ) mcpServers;

  # One permissions.allow entry per auto-approved tool: mcp__<server>__<tool>.
  # No wildcard, so a tool is approved only when it is listed in the registry.
  mcpAllowedTools = lib.concatLists (
    lib.mapAttrsToList (
      name: srv: map (tool: "mcp__${name}__${tool}") (srv.autoApprove or [ ])
    ) mcpServers
  );

  jsonFormat = pkgs.formats.json { };

  claudeGlobalConfig = {
    mcpServers = mcpServerConfigs;
    leftArrowOpensAgents = false;
  };

  claudeSettings = {
    attribution = {
      commit = "";
      pr = "";
    };
    # Claude runtime state stays review_first; Claude's own age-based cleanup
    # bounds stale state without turning it into safe_cache.
    cleanupPeriodDays = 50;
    env = {
      # Every backlog command an agent runs uses the backlog folder in the
      # home directory, whatever repository the agent works in.
      BACKLOG_CWD = "${config.home.homeDirectory}/backlog";
      BASH_DEFAULT_TIMEOUT_MS = "3000000";
      BASH_MAX_TIMEOUT_MS = "3000000";
      CLAUDE_AUTOCOMPACT_PCT_OVERRIDE = "70";
      # The upstream memory default does not describe this managed runtime.
      CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1";
      # Effort stays at the launch value, so per-turn cost and latency stay
      # predictable.
      CLAUDE_CODE_DISABLE_ADAPTIVE_THINKING = "1";
      # Keep the conversation in the terminal's native scrollback (tmux
      # copy-mode / wheel) instead of the fullscreen alt-screen renderer, so
      # long sessions can be scrolled back in tmux. Trades away alt-screen
      # mouse support and auto-copy; adopted for tmux-first operation.
      # (v2.1.132)
      CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN = "1";
      # Opt out so /fast cannot swap the model mid-session; effort is pinned at
      # launch.
      CLAUDE_CODE_DISABLE_FAST_MODE = "1";
      CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY = "1";
      CLAUDE_CODE_DISABLE_TERMINAL_TITLE = "1";
      CLAUDE_CODE_FILE_READ_MAX_OUTPUT_TOKENS = "20000";
      CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION = "false";
      # CLAUDE_CODE_SUBPROCESS_ENV_SCRUB is left unset on purpose; do not set
      # it to 1 here. Revisit only with an explicit allowed-tools set, or when
      # an Agent SDK or GitHub Actions launch is added.
      ENABLE_TOOL_SEARCH = "auto";
      IS_DEMO = "true";
    };
    hooks = {
      PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = toString (
                import ../shared/bash-hook.nix {
                  inherit pkgs scriptsDir;
                }
              );
            }
          ];
        }
      ];
    };
    # The installed git-github-operations Skill is the only git guidance.
    includeGitInstructions = false;
    language = "English";
    outputStyle = "Explanatory";
    permissions = {
      # Read/Edit-scoped secret-path deny entries (Read(**/*key*),
      # Read(**/*token*), Read(.env*), Read(~/.ssh/**), Edit(**/secrets/**),
      # Edit(.env*)) were deliberately removed here (issue #362). This is a
      # confirmed protection-loss tradeoff, not dead-code cleanup: live
      # testing in-session and current Claude Code documentation/changelog
      # both confirmed this Read/Edit-tool-level enforcement is still
      # active as of this change. It was removed anyway, by explicit
      # informed user decision, in favor of relying solely on the shared
      # Bash-hook layer (pretooluse-deny-bash.sh, byte-identical across
      # Claude Code and Codex CLI) for command-level protection -- matching
      # #363's direction of keeping this surface Bash-deny-only rather than
      # adding a Codex-side enforcing write hook with no Claude equivalent.
      # v2.1.200 made AskUserQuestion dialogs no longer auto-continue by
      # default, so in headless / panepals panes a question stalls
      # the turn indefinitely with no human to answer. Denying the tool made
      # the agent proceed on its own judgement instead.
      allow = mcpAllowedTools;
      deny = deniedBash.claudeCode.denyPermissions ++ [ "AskUserQuestion" ];
    };
    showThinkingSummaries = true;
    statusLine = {
      type = "command";
      command = ''
        ${pkgs.jq}/bin/jq -r '
          [
            (.context_window.remaining_percentage | if . == null then empty else "\(.)% left" end),
            ([.model.display_name // .model.id, .effort.level] | map(values) | join(" ")),
            .version
          ] | map(select(. != null and . != "")) | join(" · ")
        '
      '';
    };
  };

  settingsFile = jsonFormat.generate "claude-settings.json" claudeSettings;
in
{
  home = {
    file = {
      # The selected PanePals contract is included in each complete POP archive.
      # Global Skill bodies load from ~/.claude/skills/ at session start;
      # this repository discovers .claude/skills/dotfiles locally. CLAUDE.md is
      # only the minimal notification bootstrap, derived from
      # the single authored source shared/AGENTS.md (see codex/default.nix).
      ".claude/CLAUDE.md".source = ../shared/AGENTS.md;
      ".claude/scripts".source = scriptsDir;
    };

    activation = {
      # Copy settings.json as a writable file (not symlink).
      # Claude Code's /config editor writes user preferences back to settings.json;
      # a Nix store symlink would be read-only.
      claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        install -Dm644 ${settingsFile} "$HOME/.claude/settings.json"
      '';

      # CLAUDE_CONFIG_DIR puts global UI preferences and MCP servers in ~/.claude/.claude.json.
      # Replaces .mcpServers with the Nix-managed set (SSOT); stale entries are removed.
      claudeGlobalConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        TARGET="$HOME/.claude/.claude.json"
        CONFIG=${lib.escapeShellArg (builtins.toJSON claudeGlobalConfig)}
        [ -f "$TARGET" ] || { mkdir -p "$(dirname "$TARGET")"; printf '{}' > "$TARGET"; }
        ${pkgs.jq}/bin/jq --argjson config "$CONFIG" '. + $config' "$TARGET" > "$TARGET.tmp" \
          && mv "$TARGET.tmp" "$TARGET"
      '';

    };
  };
}
