# Codex CLI configuration module
# Codex CLI binary is installed from llm-agents in nix/home-manager/default.nix.
# ~/.codex/skills is managed by agent-skills.nix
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
  bashPolicy = import ../shared/bash-policy.nix { inherit pkgs; };
  inherit (bashPolicy) scriptsDir;

  tomlFormat = pkgs.formats.toml { };
  jsonFormat = pkgs.formats.json { };

  codexHooks = {
    hooks = {
      PreToolUse = import ../shared/bash-hook.nix {
        inherit pkgs scriptsDir;
      };
    };
  };

  hooksFile = jsonFormat.generate "codex-hooks.json" codexHooks;

  # Only reviewed reads skip approval. Codex also matches tool titles, so
  # check for collisions when updating the connector catalog.
  readOnlyApp = names: {
    enabled = true;
    default_tools_enabled = false;
    tools = lib.genAttrs names (_: {
      enabled = true;
      approval_mode = "approve";
    });
  };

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

    apps = {
      _default = {
        enabled = false;
        destructive_enabled = false;
        open_world_enabled = false;
      };

      # https://github.com/openai/plugins/blob/main/plugins/slack/.app.json
      "asdk_app_69a1d78e929881919bba0dbda1f6436d" = readOnlyApp [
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
      ];

      # https://github.com/openai/plugins/blob/main/plugins/gmail/.app.json
      "connector_2128aebfecb84f64a069897515042a44" = readOnlyApp [
        "gmail.batch_read_email"
        "gmail.batch_read_email_threads"
        "gmail.get_profile"
        "gmail.list_drafts"
        "gmail.list_labels"
        "gmail.list_sending_addresses"
        "gmail.read_attachment"
        "gmail.read_email"
        "gmail.read_email_thread"
        "gmail.search_email_ids"
        "gmail.search_emails"
      ];

      # https://github.com/openai/plugins/blob/main/plugins/google-calendar/.app.json
      "connector_947e0d954944416db111db556030eea6" = readOnlyApp [
        "google_calendar.batch_read_event"
        "google_calendar.fetch"
        "google_calendar.get_availability"
        "google_calendar.get_colors"
        "google_calendar.get_profile"
        "google_calendar.list_calendars"
        "google_calendar.list_event_labels"
        "google_calendar.read_event"
        "google_calendar.search"
        "google_calendar.search_events"
      ];

      # https://github.com/openai/plugins/blob/main/plugins/google-drive/.app.json
      "connector_5f3c8c41a1e54ad7a76272c89e2554fa" = readOnlyApp [
        "google_drive.export_file"
        "google_drive.fetch"
        "google_drive.fetch_file_revision"
        "google_drive.find_document_text_range"
        "google_drive.get_document"
        "google_drive.get_document_comments"
        "google_drive.get_document_paragraph_range"
        "google_drive.get_document_tables"
        "google_drive.get_document_text"
        "google_drive.get_file_comments"
        "google_drive.get_file_metadata"
        "google_drive.get_presentation"
        "google_drive.get_presentation_comments"
        "google_drive.get_presentation_outline"
        "google_drive.get_presentation_tables"
        "google_drive.get_presentation_text"
        "google_drive.get_profile"
        "google_drive.get_slide"
        "google_drive.get_slide_thumbnail"
        "google_drive.get_spreadsheet_cells"
        "google_drive.get_spreadsheet_comments"
        "google_drive.get_spreadsheet_metadata"
        "google_drive.get_spreadsheet_range"
        "google_drive.get_spreadsheet_ranges"
        "google_drive.list_drives"
        "google_drive.list_file_revisions"
        "google_drive.list_folder"
        "google_drive.list_folder_page"
        "google_drive.recent_documents"
        "google_drive.search"
        "google_drive.search_spreadsheet_rows"
      ];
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
    };
  };

  # Base config file in Nix store (used as template by activation script)
  baseConfigFile = tomlFormat.generate "codex-config-base.toml" codexConfig;

  configTools = pkgs.callPackage ../../../packages/go-tools.nix { };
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
    # Shared policy and command lookup.
    ".codex/scripts".source = scriptsDir;
    # Hooks config (Nix store, rebuild required to update)
    ".codex/hooks.json".source = hooksFile;
  };

  # Preserve Codex project decisions and hook reviews across switches.
  home.activation.generateCodexConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    CODEX_BASE_CONFIG="${baseConfigFile}" \
      CODEX_OUTPUT="${homeDir}/.codex/config.toml" \
      ${configTools}/bin/codex-generate-config
  '';

}
