# Single source of truth (SSOT) for allowed Bash commands.
# Both Claude Code and Codex CLI consume this module's pre-computed outputs.
# Paired with bash-commands-denied.nix: this file is the default-deny
# allowlist gate (checked first); the deny file supplies friendlier,
# specific messages for the commands most likely to be attempted anyway.
#
# ── Model ──────────────────────────────────────────────────────────────
#
# Default-deny: a Bash command is allowed only if it matches an entry
# here, or the dedicated grep/rg procedural check in
# pretooluse-deny-bash.sh (too shape-sensitive for a single regex entry;
# see that script's `check_grep_rg_allow` for the exact, already
# approver-reviewed rule set). Every other command is denied, whether or
# not it also happens to match a bash-commands-denied.nix entry.
#
# ── Usage ──────────────────────────────────────────────────────────────
#
#   allowedBash = import ./bash-commands-allowed.nix { };
#
#   # Both Claude Code and Codex CLI
#   home.file."...".source = allowedBash.patternsFile;
#   (merged into the same generated file as bash-commands-denied.nix's
#   patternsFile by the caller -- see claude/default.nix and
#   codex/default.nix)
#
# ── Entry Fields ───────────────────────────────────────────────────────
#
# argv (required)
#   - Token array used to auto-derive hookRegex (same derivation rules as
#     bash-commands-denied.nix: 1 token -> anchored single-command match,
#     2+ tokens -> ordered substring match with a word-boundary tail).
#
# anchored (optional, default: true)
#   - false -> uses (^|[[:space:]]) instead of ^ so the pattern can match
#     after wrapper prefixes inside the fragment (bash -c, env, exec).
#     Not expected to be needed for read-only allowlist entries, but kept
#     for symmetry with the deny file's field shape.
#
# hookRegex (optional)
#   - Verbatim regex string; overrides auto-derived hookRegex entirely.
#
# note (required)
#   - Human-readable reason this command is safe to auto-allow. Not shown
#     to the agent (allow decisions don't need a repair hint); documents
#     the review rationale for humans reading this file.
#
# ── Adding a new entry ─────────────────────────────────────────────────
#
#   1. Add { argv = [...]; note = "..."; } below.
#   2. Confirm the command is genuinely side-effect-free and cannot be
#      abused via argument injection (see the exclusion notes at the
#      bottom of this file before adding anything that can write, invoke
#      a subshell/system() call, or read environment/secret material).
#   3. Run: home-manager switch
#   4. Both Claude Code and Codex CLI pick up the change automatically.
#
# ── Scope ──────────────────────────────────────────────────────────────
#
# This file covers Bash command allow rules ONLY. It has no effect on
# `permissions.deny` (Claude's own native, harness-level denials for
# truly dangerous commands, e.g. `rm`, `sudo`) or on Codex/Claude
# filesystem and network sandbox settings -- those remain separate,
# orthogonal controls.
_:
let
  entries = [
    {
      argv = [ "panepals" ];
      note = "The PanePals CLI is the approval channel itself; denying the CLI here would be circular. Its execute-heredoc subcommand can run caller source after typed approval or the documented advisory path; this allowlist entry does not approve that source or bypass human/runtime gates. A send-heredoc call's --to/--body-carrying heredoc is shell redirection syntax resolved by bash before the CLI ever receives stdin, not CLI-internal data handling -- the shared hook's mask_heredoc_bodies (issue #355) is what keeps a QUOTED heredoc body (<<'DELIM') inert for this allow entry; an unquoted delimiter (<<DELIM) is deliberately left unmasked and fully scanned, because bash itself expands substitutions inside that body as live syntax.";
    }
    {
      argv = [ "ls" ];
      note = "Read-only directory listing.";
    }
    {
      argv = [ "pwd" ];
      note = "Read-only cwd report.";
    }
    {
      argv = [ "cat" ];
      note = "Read-only file output. Callers wanting write/exec side effects need shell metacharacters, which the shared hook's chaining/substitution/redirection check rejects before this allowlist is even consulted.";
    }
    {
      argv = [ "head" ];
      note = "Read-only partial file output.";
    }
    {
      argv = [ "tail" ];
      note = "Read-only partial file output.";
    }
    {
      argv = [ "wc" ];
      note = "Read-only counting.";
    }
    {
      argv = [ "sort" ];
      note = "Reads files or stdin. The hook denies -o/--output (writes a file), --compress-program (runs a program) and -T/--temporary-directory, including abbreviated long options.";
    }
    {
      argv = [ "uniq" ];
      note = "Reads a file or stdin. The second positional argument is an output file, so the hook denies more than one.";
    }
    {
      argv = [ "cut" ];
      note = "Reads files or stdin. GNU and BSD cut have no output-file option.";
    }
    {
      argv = [ "date" ];
      note = "Informational, no side effects.";
    }
    {
      argv = [ "whoami" ];
      note = "Informational, no side effects.";
    }
    {
      argv = [ "which" ];
      note = "Informational, no side effects.";
    }
    {
      argv = [ "echo" ];
      note = "Informational; writes only to stdout unless redirected, which is rejected upstream.";
    }
    {
      argv = [
        "git"
        "status"
      ];
      hookRegex = "a^";
      note = "Read-only repository inspection. Git allow is implemented procedurally in pretooluse-deny-bash.sh so command-local config, aliases, and global options are parsed before any allow decision.";
    }
    {
      argv = [
        "git"
        "diff"
      ];
      hookRegex = "a^";
      note = "Read-only repository inspection. Git allow is implemented procedurally in pretooluse-deny-bash.sh so diff output modes and pathspecs are classified before any allow decision.";
    }
    {
      argv = [
        "git"
        "log"
      ];
      hookRegex = "a^";
      note = "Read-only repository inspection. Git allow is implemented procedurally in pretooluse-deny-bash.sh so patch-producing options and pathspecs are classified before any allow decision.";
    }
    {
      argv = [
        "git"
        "show"
      ];
      hookRegex = "a^";
      note = "Read-only repository inspection. Git allow is implemented procedurally in pretooluse-deny-bash.sh so blob, patch, and metadata-only forms are classified before any allow decision.";
    }
    {
      argv = [
        "git"
        "branch"
      ];
      # Deliberately narrower than the auto-derived tail, and fully
      # end-anchored (not the usual "space-or-end" tail): the standard
      # `([[:space:]]|$)` tail only requires ONE space after "branch" and
      # does not care what follows, so "git branch -d stale" would still
      # match it -- verified by a real pipe-test during implementation,
      # which caught exactly this before it shipped. Requiring `$`
      # immediately (after an optional "--list") makes this match ONLY
      # the bare no-argument list form or "git branch --list", never a
      # form carrying -d/-D/--delete, which stay denied.
      hookRegex = "a^";
      note = "Read-only branch listing only, implemented procedurally in pretooluse-deny-bash.sh alongside the other Git allow decisions.";
    }
    # grep, rg and ripgrep are listed as data only. hookRegex "a^" never
    # matches, so these entries allow nothing; the allow decision stays in
    # check_grep_rg_allow (pretooluse-deny-bash.sh). They exist so names in
    # the denial summary come from the entries. lookupLine = false keeps them
    # out of the per-entry lookup lines: grepRgSummary already describes them.
    {
      argv = [ "grep" ];
      hookRegex = "a^";
      lookupLine = false;
      note = "Allowed only in the single shape that check_grep_rg_allow accepts (with its secret and pipe limits).";
    }
    {
      argv = [ "rg" ];
      hookRegex = "a^";
      lookupLine = false;
      note = "Allowed only in the single shape that check_grep_rg_allow accepts (with its secret and pipe limits).";
    }
    {
      argv = [ "ripgrep" ];
      hookRegex = "a^";
      lookupLine = false;
      note = "Allowed only in the single shape that check_grep_rg_allow accepts (with its secret and pipe limits).";
    }
  ];

  # Auto-derive hookRegex from argv (same derivation as
  # bash-commands-denied.nix's mkHookRegex, duplicated here rather than
  # shared to keep each file independently readable end-to-end).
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

  # Short reason for the agent-facing lookup: the first sentence of the
  # review note, so the list cannot drift from the entries above.
  shortReason =
    note:
    let
      first = builtins.head (builtins.split "\\. " note);
      stripped = builtins.match "(.*)\\." first;
    in
    (if stripped == null then first else builtins.head stripped) + ".";

in
{
  inherit entries;

  # One "- <argv>: <reason>" line per allowlist entry, for the generated
  # agent-facing lookup file (see bash-commands-denied.nix lookupText).
  # Entries with hookRegex "a^" never match the generated patterns; the hook
  # admits them procedurally (git_fragment_is_safe_allow), so say so.
  lookupLines = map (
    cmd:
    "- ${builtins.concatStringsSep " " cmd.argv}: ${shortReason cmd.note}"
    + (
      if (cmd.hookRegex or "") == "a^" then
        " (procedural: read-only forms only; the hook parses the options itself, see pretooluse-deny-bash.sh)"
      else
        ""
    )
  ) (builtins.filter (cmd: cmd.lookupLine or true) entries);

  # Two manual links remain, both in pretooluse-deny-bash.sh: grep/rg are
  # allowed by check_grep_rg_allow (their entries above are data only), and
  # the git entries marked procedural above are admitted by
  # git_fragment_is_safe_allow.
  # Keep this summary and the "read-only forms only" wording in step with them.
  grepRgSummary = ''
    - grep, rg, ripgrep: allowed as a single command, or as `cd <path> && grep ...` (exactly one &&). Rejected: ; | & < > backticks, $( ), <( ), >( ), newlines, and paths or patterns that look like secrets (for example key, token, secret, credential, password, .env, .ssh). The grep/rg part itself must not contain rm, sudo, curl or wget.
  '';

  # One compact line for the hook's denial message. Every name comes from the
  # entries above: plain commands by name, the git entries folded into one
  # item. The closing marker is fixed text that points at the lookup file.
  denialSummaryLine =
    let
      isGit = cmd: builtins.head cmd.argv == "git";
      plain = builtins.filter (cmd: !(isGit cmd)) entries;
      gitSubs = map (cmd: builtins.concatStringsSep " " (builtins.tail cmd.argv)) (
        builtins.filter isGit entries
      );
      names =
        (map (cmd: builtins.concatStringsSep " " cmd.argv) plain)
        ++ (if gitSubs == [ ] then [ ] else [ "git ${builtins.concatStringsSep "/" gitSubs}" ]);
    in
    "Allowed without approval: ${builtins.concatStringsSep ", " names} (git, grep/rg: limits in the file)";

  # Generated array fragment, merged into the same generated patterns
  # file as bash-commands-denied.nix's DENY_PATTERNS by the caller (see
  # claude/default.nix and codex/default.nix), so the shared hook script
  # sources one file with both ALLOW_PATTERNS and DENY_PATTERNS defined.
  allowPatternsFragment = ''
    ALLOW_PATTERNS=(
    ${builtins.concatStringsSep "\n" (map (cmd: "  '${mkHookRegex cmd}'") entries)}
    )
  '';
}
