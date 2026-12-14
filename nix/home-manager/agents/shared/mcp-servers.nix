# Shared MCP server definitions for Claude Code and Codex CLI
# Used by claude/default.nix and codex/default.nix
#
# autoApprove is a local field: the tool names of that server which both
# clients run without a prompt. The consumers strip it before serializing the
# server entry and turn it into one explicit permission entry per tool for
# Claude Code and one per-tool approval table for Codex. Servers without the
# field are unchanged: no entry is added for their tools.
{
  pkgs,
  inputs,
  homeDir,
}:
let
  backlogMd = inputs.backlog-md.packages.${pkgs.stdenv.hostPlatform.system}.default;

  # The one list that decides which Backlog.md tools run without a prompt.
  # It holds all 24 tools of the pinned server, archive and delete included on
  # purpose: changes are recoverable from the git history of the backlog
  # folder. task_delete and document_delete act only on items that are already
  # archived. To approve fewer tools, remove names here; nothing else changes.
  # The names pin the tool list of the pinned Backlog.md. A tool that a later
  # Backlog.md bump adds or renames is not listed here, so it is not
  # auto-approved (Claude Code prompts; Codex falls back to its default,
  # annotation-based approval). Update this list on each Backlog.md pin bump.
  # Tool names are those of the pinned Backlog.md MCP server.
  backlogAutoApprovedTools = [
    "get_backlog_instructions"
    "task_create"
    "task_list"
    "task_search"
    "task_edit"
    "task_view"
    "task_archive"
    "task_delete"
    "task_restore"
    "milestone_list"
    "milestone_add"
    "milestone_rename"
    "milestone_remove"
    "milestone_archive"
    "definition_of_done_defaults_get"
    "definition_of_done_defaults_upsert"
    "document_list"
    "document_view"
    "document_create"
    "document_update"
    "document_archive"
    "document_restore"
    "document_delete"
    "document_search"
  ];
in
# Claude.ai account connectors can still appear in Claude Code separately.
{
  backlog = {
    command = "${backlogMd}/bin/backlog";
    args = [
      "mcp"
      "start"
      "--cwd"
      "${homeDir}/backlog"
    ];
    autoApprove = backlogAutoApprovedTools;
  };
}
