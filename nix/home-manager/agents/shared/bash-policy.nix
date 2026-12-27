# Nix owns the command list, shell-guard checks the parsed arguments.
{ pkgs }:
let
  inherit (pkgs) lib;
  allow = [
    "panepals"
    "ls"
    "pwd"
    "cat"
    "head"
    "tail"
    "wc"
    "sort"
    "uniq"
    "cut"
    "date"
    "whoami"
    "which"
    "echo"
    "grep"
    "rg"
    "ripgrep"
    "git status"
    "git diff"
    "git log"
    "git show"
    "git branch"
    "backlog task list"
    "backlog task view"
    "backlog task create"
    "backlog task edit"
    "backlog search"
    "backlog board view"
  ];
  deny = {
    "git push" =
      "pushing is denied; stop after local verification and report the branch and commit instead";
    "git rebase" =
      "rebase is denied; make a new commit or request an explicit rollback or rewrite task instead";
    "git reset" =
      "reset is denied; inspect with git status or git diff and use apply_patch or an explicit rollback task instead";
    "git commit --amend" =
      "amend is denied because it creates a force-push requirement; make a new commit and report the new hash instead";
    "git merge" =
      "merge is denied; keep the branch linear and use a new commit or ask for explicit integration instructions";
    "git branch -d" =
      "branch deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    "git branch -D" =
      "branch force-deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    "git branch --delete" =
      "branch deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    "git branch --delete --force" =
      "branch force-deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    rm = "rm is denied; move the target to /tmp/ or edit it surgically with apply_patch instead";
    sudo = "sudo is denied; stay within user permissions or report the exact manual step that requires elevation";
    "aws sso login" =
      "aws sso login is denied; ask the user to run the login in their own tmux pane and continue only after credentials already exist";
    "tmux select-pane -T" =
      "tmux pane-title renames are denied because some unbound panes still use title-based discovery; keep the current pane title and report the needed role change instead";
  };
  lookup = pkgs.writeText "allowed-bash-commands.txt" ''
    1. Allowed without approval, subject to argument checks
    ${lib.concatStringsSep ", " allow}

    Run one simple command at a time. No chains, pipelines, substitutions or
    file redirects. Use literal arguments and quote heredoc delimiters.
    File readers and Git patch commands reject sensitive paths. Git branch
    only lists branches. Search commands have stricter keyword limits.
    Avoid output options, program execution and extra uniq destinations.

    2. Other commands need review through panepals execute-heredoc.
    Follow the hints below instead for explicitly denied commands.

    3. Denied with a specific hint
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: reason: "- ${name}: ${reason}") deny)}
  '';
in
{
  scriptsDir = pkgs.linkFarm "bash-policy" {
    "policy.json" = pkgs.writeText "policy.json" (builtins.toJSON { inherit allow deny; });
    "allowed-bash-commands.txt" = lookup;
  };

  # Keep Claude's native deny rules in addition to the shared hook.
  denyPermissions = [
    "Bash(rm *)"
    "Bash(sudo *)"
    "Bash(aws sso login*)"
    "Bash(tmux select-pane -T*)"
  ];
}
