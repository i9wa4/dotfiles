# Single source of truth (SSOT) for denied Bash commands.
# Both Claude Code and Codex CLI consume this module's pre-computed outputs.
#
# Default-deny model: bash-commands-allowed.nix's ALLOW_PATTERNS (plus a
# dedicated grep/rg procedural rule in pretooluse-deny-bash.sh) is the
# primary gate, checked first. This file's DENY_PATTERNS no longer decide
# whether a command runs -- every command that misses the allowlist is
# denied regardless. What this file still controls: the specific,
# friendlier repair message shown for a known-bad command that also
# misses the allowlist (as almost all of them do, by design), versus the
# generic default-deny message for anything else.
#
# ── Usage ──────────────────────────────────────────────────────────────
#
#   deniedBash = import ./bash-commands-denied.nix { inherit pkgs; };
#
#   # Claude Code
#   permissions.deny = deniedBash.claudeCode.denyPermissions ++ [ ... ];
#   home.file."...".source = deniedBash.claudeCode.patternsFile;
#
#   # Codex CLI
#   # nix/home-manager/agents/codex/default.nix links patternsFile beside
#   # pretooluse-deny-bash.sh and registers that script as a PreToolUse hook.
#
# ── Data Flow ──────────────────────────────────────────────────────────
#
#   entries (below)                    bash-commands-allowed.nix entries
#   │                                   │
#   ├── claudeCode.denyPermissions      └── allowPatternsFragment
#   │   ─► ~/.claude/settings.json          (ALLOW_PATTERNS array)
#   │      permissions.deny                  │
#   │   (only entries with                   │
#   │   claudeSettingsJson = true)            │
#   │   Format: Bash(<glob>),                 │
#   │   glob auto-derived from argv           │
#   │                                         │
#   └── claudeCode.patternsFile ◄─────────────┘
#       ─► ~/.claude/scripts/deny-bash-patterns.sh
#          ~/.codex/scripts/deny-bash-patterns.sh
#       (DENY_PATTERNS from this file's entries, ALLOW_PATTERNS merged in
#       from bash-commands-allowed.nix, hookRegex auto-derived from argv
#       in both files)
#       Sourced by pretooluse-deny-bash.sh at runtime.
#
# ── Entry Fields ───────────────────────────────────────────────────────
#
# argv (required)
#   - Token array used to auto-derive hookRegex
#   - hookRegex derivation:
#       1 token  → ^token([[:space:]]|$)
#       2+ tokens → ^token1.*token2
#
# justification (required)
#   - Human-readable denial + repair hint for the shared PreToolUse hook
#
# claudeSettingsJson (optional, default: false)
#   - true → also add to ~/.claude/settings.json permissions.deny
#   - Auto-derives glob from argv: 1 token → "token *", 2+ → joined + *
#   - Use for truly dangerous commands (Claude won't even attempt them)
#
# anchored (optional, default: true)
#   - false → uses (^|[[:space:]]) instead of ^ so the pattern can match after
#     wrapper prefixes inside the fragment (bash -c, env, exec, etc.)
#   - Use for high-consequence operations (push, reset, rebase, etc.)
#
# hookRegex (optional)
#   - Verbatim regex string; overrides auto-derived hookRegex entirely
#   - Use when argv-based derivation produces an over-broad pattern
#
# ── Adding a new entry ─────────────────────────────────────────────────
#
#   1. Add { argv = [...]; justification = "..."; } below
#      (add claudeSettingsJson = true for truly dangerous commands)
#   2. Run: home-manager switch
#   3. Both Claude Code and Codex CLI pick up the change automatically
#
# ── Scope ──────────────────────────────────────────────────────────────
#
# This file covers Bash command deny rules ONLY.
# File access restrictions (Read/Write deny patterns) are defined directly in
# claude/default.nix. Codex filesystem and network blast-radius controls remain
# sandbox/approval settings, not duplicated command-deny rules.
{ pkgs }:
let
  entries = [
    {
      argv = [
        "git"
        "-C"
      ];
      # `\s` is PCRE; bash `[[ =~ ]]` uses POSIX ERE where `\s` is just `s`.
      # Use `[[:space:]]` so the regex actually matches `git -C <path>`.
      hookRegex = "^git[[:space:]]+-C[[:space:]]";
      justification = "git -C is denied in agent workflows because shell cwd and direnv stay in the current workspace; cd into the target repository/worktree first so direnv loads, then run git normally";
    }
    {
      argv = [
        "git"
        "push"
      ];
      anchored = false;
      justification = "pushing is denied; stop after local verification and report the branch and commit instead";
    }
    {
      argv = [
        "git"
        "rebase"
      ];
      anchored = false;
      justification = "rebase is denied; make a new commit or request an explicit rollback or rewrite task instead";
    }
    {
      argv = [
        "git"
        "reset"
      ];
      anchored = false;
      justification = "reset is denied; inspect with git status or git diff and use apply_patch or an explicit rollback task instead";
    }
    {
      argv = [
        "git"
        "commit"
        "--amend"
      ];
      anchored = false;
      justification = "amend is denied because it creates a force-push requirement; make a new commit and report the new hash instead";
    }
    {
      argv = [
        "git"
        "merge"
      ];
      anchored = false;
      justification = "merge is denied; keep the branch linear and use a new commit or ask for explicit integration instructions";
    }
    {
      argv = [
        "git"
        "branch"
        "-d"
      ];
      anchored = false;
      justification = "branch deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    }
    {
      argv = [
        "git"
        "branch"
        "-D"
      ];
      anchored = false;
      justification = "branch force-deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    }
    {
      argv = [
        "git"
        "branch"
        "--delete"
      ];
      anchored = false;
      justification = "branch deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    }
    {
      argv = [
        "git"
        "branch"
        "--delete"
        "--force"
      ];
      anchored = false;
      justification = "branch force-deletion is denied; leave branch cleanup to the user and report the stale branch instead";
    }
    {
      argv = [ "rm" ];
      anchored = false;
      # Override: \b is not POSIX ERE; causes false positives on paths like "dataplatform".
      # Require rm to be preceded by start-of-fragment or whitespace instead.
      hookRegex = "(^|[[:space:]])rm([[:space:]]|$|-)";
      justification = "rm is denied; move the target to /tmp/ or edit it surgically with apply_patch instead";
      claudeSettingsJson = true;
    }
    {
      argv = [ "sudo" ];
      anchored = false;
      justification = "sudo is denied; stay within user permissions or report the exact manual step that requires elevation";
      claudeSettingsJson = true;
    }
    {
      argv = [
        "aws"
        "sso"
        "login"
      ];
      anchored = false;
      justification = "aws sso login is denied; ask the user to run the login in their own tmux pane and continue only after credentials already exist";
      claudeSettingsJson = true;
    }
    {
      argv = [
        "tmux"
        "select-pane"
        "-T"
      ];
      anchored = false;
      justification = "tmux pane-title renames are denied because role identity depends on pane_title; keep the current pane title and report the needed role change instead";
      claudeSettingsJson = true;
    }
  ];

  # Allowed-command SSOT (default-deny gate, checked before these deny
  # patterns). The former standalone `allowPrefixBypass` mechanism
  # (bypassing the deny check for `tmux-a2a-postman`) is retired in favor
  # of that tool having a first-class, self-contained entry there.
  allowedBash = import ./bash-commands-allowed.nix { };

  # Hook arg-value strip: for each arg name listed here, the quoted value
  # immediately following the arg gets replaced with "" before the allow
  # and denial-message pattern checks. The rest remains visible to both.
  # Example: `git commit -m "fix: rm dead code"` has "rm" stripped from the
  # message, so the rm deny does not false-positive. Meanwhile
  # `git commit -m "msg" --amend` strips the message but leaves --amend
  # intact, so the --amend deny still fires.
  # This is consumed by the shared PreToolUse hook for both runtimes before
  # matching allowlist and denial-message patterns.
  stripDataArgs = [
    "-m"
  ];

  # Auto-derive hookRegex from argv (applied per shell fragment after ;&| split):
  #   1 token  → ^token([[:space:]]|$) (must be the command, not an argument)
  #   2+ tokens → ^token1.*tokenN([[:space:]]|$) (last token anchored at a word
  #     boundary so substrings like "merge" inside "--no-merges" do not match)
  #   anchored = false → use (^|[[:space:]]) instead of ^ so wrapper prefixes
  #     (bash -c, env, exec) are caught without relying on non-POSIX \b
  #   hookRegex override → use verbatim (ignores anchored field)
  mkHookRegex =
    cmd:
    cmd.hookRegex or (
      let
        anchored = cmd.anchored or true;
        prefix = if anchored then "^" else "(^|[[:space:]])";
        tail = "([[:space:]]|$)";
      in
      if builtins.length cmd.argv == 1 then
        "${prefix}${builtins.head cmd.argv}${tail}"
      else
        prefix + builtins.concatStringsSep ".*" cmd.argv + tail
    );

  # Auto-derive claudeGlob from argv (for entries with claudeSettingsJson = true):
  #   1 token  → "token *" (space before * to require an argument)
  #   2+ tokens → "token1 token2*" (no space, matches with or without trailing args)
  mkClaudeGlob =
    cmd:
    if builtins.length cmd.argv == 1 then
      "${builtins.head cmd.argv} *"
    else
      builtins.concatStringsSep " " cmd.argv + "*";

  # Agent-facing lookup of what the Bash hook allows, sends to the approver
  # or denies with a hint. Rendered from the same entries the hook consumes.
  # Examples for section 2 of the lookup. A candidate that is also a denied
  # command (same argv) is dropped, so section 2 cannot offer a command that
  # section 3 lists as denied.
  deniedArgvStrings = map (cmd: builtins.concatStringsSep " " cmd.argv) entries;
  needsApproverExamples = builtins.concatStringsSep ", " (
    builtins.filter (example: !(builtins.elem example deniedArgvStrings)) [
      "gh"
      "git fetch"
      "git checkout"
      "git commit"
      "git push"
      "nix"
    ]
  );

  lookupText = ''
    Allowed Bash commands (generated from bash-commands-allowed.nix and bash-commands-denied.nix; do not edit)

    1. Allowed without approval: run these directly
    ${builtins.concatStringsSep "\n" allowedBash.lookupLines}
    ${allowedBash.grepRgSummary}
    Limits for every allowed command: each part of a pipeline must be on this list; no redirection (> >>), no $(...) or backticks, no ; or && chaining onto other commands except the grep/rg form above; cat, head, tail, wc, sort, uniq, cut, git show and grep on secret-looking paths are blocked (for example key, token, secret, credential, password, api_key, private_key, .env, .ssh, .netrc, id_rsa, id_ed25519, .kube/config, /etc/shadow; the hook's own check is the full list). Git commands are allowed in read-only forms only.

    2. Needs the approver: everything not listed above, for example ${needsApproverExamples}, test runners, and anything that writes. Do not request approval for forms listed in section 3; follow their hint instead. Run it with: panepals execute-heredoc --reason <why> on quoted heredoc stdin. Batch related commands into one call.

    3. Denied with a specific hint: the hook names the fix in its message; follow it instead of retrying
    ${builtins.concatStringsSep "\n" (
      map (cmd: "- ${builtins.concatStringsSep " " cmd.argv}: ${cmd.justification}") entries
    )}
  '';

in
{
  inherit entries;

  claudeCode = {
    # Plain-text lookup file installed beside the hook script.
    lookupFile = pkgs.writeText "allowed-bash-commands.txt" lookupText;

    # permissions.deny entries (only commands with claudeSettingsJson = true)
    denyPermissions = map (cmd: "Bash(${mkClaudeGlob cmd})") (
      builtins.filter (cmd: cmd.claudeSettingsJson or false) entries
    );

    # Generated patterns file for the PreToolUse hook. Merges this file's
    # deny entries with bash-commands-allowed.nix's allow entries into one
    # sourced file, so the shared hook script has both arrays from a
    # single source. Default-deny model: the hook checks ALLOW_PATTERNS
    # (plus its dedicated grep/rg procedural rule) first; DENY_PATTERNS
    # exists only to give a specific, friendlier message to commands that
    # are both off the allowlist and already known-bad.
    patternsFile = pkgs.writeText "deny-bash-patterns.sh" ''
      # Auto-generated by home-manager from bash-commands-denied.nix and
      # bash-commands-allowed.nix. Do not edit manually — run: home-manager switch
      ${allowedBash.allowPatternsFragment}
      ALLOWED_SUMMARY=${pkgs.lib.escapeShellArg allowedBash.denialSummaryLine}
      DENY_PATTERNS=(
      ${builtins.concatStringsSep "\n" (
        map (cmd: "  ${pkgs.lib.escapeShellArg (mkHookRegex cmd)}") entries
      )}
      )
      DENY_JUSTIFICATIONS=(
      ${builtins.concatStringsSep "\n" (
        map (cmd: "  '${builtins.replaceStrings [ "'" ] [ "'\\''" ] cmd.justification}'") entries
      )}
      )
      STRIP_DATA_ARGS=(
      ${builtins.concatStringsSep "\n" (map (a: "  '${a}'") stripDataArgs)}
      )
    '';
  };

}
