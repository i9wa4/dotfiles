# Environment for the agents (Claude Code and Codex CLI) only: it points
# Backlog.md at the shared board in the home directory, so the allowed backlog
# commands never act on whichever project they find from the working directory.
# BACKLOG_CWD is the variable Backlog.md reads; PANEPALS_BACKLOG_ROOT carries
# the same path for tools that read that name. Both come from the one value
# below, and the agent-backlog-env check fails if either is missing or they
# differ.
# Both agent modules import this file, so the board path is written once.
# It is not a home.sessionVariables entry and is not set in any shell startup
# file, so the interactive shell keeps its own backlog behavior.
{ homeDir }:
let
  boardRoot = "${homeDir}/backlog";
in
{
  inherit boardRoot;
  env = {
    BACKLOG_CWD = boardRoot;
    PANEPALS_BACKLOG_ROOT = boardRoot;
  };
}
