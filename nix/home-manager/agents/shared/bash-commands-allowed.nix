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
    {
      argv = [ "backlog" ];
      hookRegex = "a^";
      proceduralText = "procedural: only the subcommands and forms listed in the limits line; the hook parses the subcommand itself, see pretooluse-deny-bash.sh";
      note = "Backlog.md task reads, task writes (create and edit) and the board on screen. Allowed only as the exact paths that backlog_fragment_is_safe_allow in pretooluse-deny-bash.sh accepts; every other subcommand keeps the normal prompt.";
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

  # Parameters of the two procedural allow checks in pretooluse-deny-bash.sh
  # (check_grep_rg_allow and git_fragment_is_safe_allow). They are data only:
  # the hook reads them as bash arrays from the generated patterns file, and
  # the lookup text below is rendered from the same lists. The control flow
  # (for example the single `cd <path> && ...` form) stays in the script.
  # Changing a list changes what the hook allows or denies; review it as such.
  allowParams = {
    grepRg = {
      # Command words the grep/rg check accepts (bare or followed by a space).
      commandWords = [
        "grep"
        "rg"
        "ripgrep"
      ];
      # A command containing any of these anywhere is rejected outright
      # (the last two are a newline and a carriage return).
      rejectedSubstrings = [
        ";"
        "|"
        "`"
        "$("
        "<("
        ">("
        "<"
        ">"
        "\n"
        "\r"
      ];
      # Bare, case-insensitive substrings that look like secrets. Kept apart
      # from secret.words below on purpose: this list is substring-based, that
      # one is word-based, and merging them would change decisions.
      secretSubstrings = [
        "key"
        "token"
        "secret"
        ".env"
        ".ssh"
        "credential"
        "password"
      ];
      # The command part must not contain these (note the trailing space).
      rejectedWords = [
        "rm "
        "sudo "
        "curl "
        "wget "
      ];
    };
    # File names removed from the text before any secret check runs: they are
    # configuration or templates, not secret stores.
    harmlessNames = [
      ".envrc"
      ".env.example"
    ];
    secret = {
      # Whole words (a trailing "s" is accepted by the hook).
      words = [
        "key"
        "token"
        "secret"
        "credential"
        "password"
      ];
      compounds = [
        "api_key"
        "secret_key"
        "private_key"
        "access_token"
      ];
      # Path segments or file names, bounded by space, "/" or ":".
      segmentNames = [
        ".ssh"
        "id_rsa"
        "id_ed25519"
        ".netrc"
        ".pgpass"
        ".npmrc"
        "server.pem"
        ".kube/config"
      ];
      # Absolute paths, bounded by space or ":".
      absolutePaths = [ "/etc/shadow" ];
      # Commands whose path arguments get the word-based secret check.
      sensitiveCommands = [
        "cat"
        "head"
        "tail"
        "wc"
        "sort"
        "uniq"
        "cut"
        "grep"
        "rg"
        "ripgrep"
      ];
    };
    git = {
      subcommands = [
        "status"
        "show"
        "log"
        "diff"
      ];
      # `git branch` is allowed bare, or with exactly this one argument.
      branchListOptions = [ "--list" ];
      # Global options skipped without a value.
      globalFlags = [
        "--no-pager"
        "--paginate"
        "-p"
        "--no-replace-objects"
        "--no-optional-locks"
        "--bare"
      ];
      # Global options that take the next word as a value.
      globalValueOptions = [
        "-C"
        "-c"
        "--git-dir"
        "--work-tree"
        "--namespace"
        "--config-env"
        "--exec-path"
      ];
      # Global options accepted in the joined `--name=value` form.
      globalJoinedOptions = [
        "--git-dir"
        "--work-tree"
        "--namespace"
        "--config-env"
        "--exec-path"
      ];
      # Options that turn on patch output (exact match, then prefix match).
      patchOptions = [
        "-p"
        "-u"
        "-U"
        "--patch"
        "--unified"
      ];
      patchOptionPrefixes = [
        "-U"
        "--patch="
        "--patch-with-"
        "--unified="
      ];
      showMetadataOptions = [
        "--no-patch"
        "-s"
        "--stat"
        "--shortstat"
        "--numstat"
        "--name-only"
        "--name-status"
        "--summary"
        "--raw"
      ];
      diffMetadataOptions = [
        "--name-only"
        "--name-status"
        "--stat"
        "--shortstat"
        "--numstat"
        "--summary"
        "--raw"
        "--quiet"
      ];
      # Pathspec magic that still means a literal path.
      literalPathspecMagic = [
        "literal"
        "top,literal"
        "literal,top"
      ];
      # A path argument containing any of these is treated as a pattern.
      unsafePathChars = [
        "*"
        "?"
        "["
        "]"
        "{"
        "}"
      ];
    };
    # Backlog.md (the `backlog` command), as an allow-list of exact paths.
    # The hook looks only at the first one or two words after `backlog`;
    # Backlog.md has no options before the subcommand, so any other first word
    # is not allowed, and neither is `backlog` with nothing after it. To widen
    # the rule later, add a subcommand to `subcommands`, or a
    # "<subcommand> <action>" pair to `actions`. The agents' environment points
    # Backlog.md at the shared board (shared/backlog-env.nix), and a command
    # that starts with anything but `backlog` is not allowed.
    backlog = {
      # First word allowed with any further arguments: task search.
      subcommands = [ "search" ];
      # "<first word> <second word>" allowed with any further arguments:
      # task reads and writes, and the board view.
      actions = [
        "task list"
        "task view"
        "task create"
        "task edit"
        "board view"
      ];
      # First word allowed only when nothing follows it (the board on screen).
      alone = [ "board" ];
      # An allowed path keeps the prompt when any word is one of these, or one
      # of these followed by `=`. --watch keeps the command running instead of
      # returning (task list --json --watch); --cwd chooses another board.
      # Upstream has no short form of either.
      promptedOptions = [
        "--watch"
        "--cwd"
      ];
    };
  };

  # Bash array lines for the parameters above. `escape` is
  # lib.escapeShellArg, passed in by the caller (this file takes no lib).
  mkParamsFragment =
    escape:
    let
      arr = name: list: "${name}=(\n${builtins.concatStringsSep "\n" (map (s: "  ${escape s}") list)}\n)";
      p = allowParams;
    in
    builtins.concatStringsSep "\n" [
      (arr "GREP_RG_COMMAND_WORDS" p.grepRg.commandWords)
      (arr "GREP_RG_REJECTED_SUBSTRINGS" p.grepRg.rejectedSubstrings)
      (arr "GREP_RG_SECRET_SUBSTRINGS" p.grepRg.secretSubstrings)
      (arr "GREP_RG_REJECTED_WORDS" p.grepRg.rejectedWords)
      (arr "HARMLESS_NAMES" p.harmlessNames)
      (arr "SECRET_WORDS" p.secret.words)
      (arr "SECRET_COMPOUNDS" p.secret.compounds)
      (arr "SECRET_SEGMENT_NAMES" p.secret.segmentNames)
      (arr "SECRET_ABSOLUTE_PATHS" p.secret.absolutePaths)
      (arr "SECRET_ARGUMENT_SENSITIVE_COMMANDS" p.secret.sensitiveCommands)
      (arr "GIT_SUBCOMMANDS" p.git.subcommands)
      (arr "GIT_BRANCH_LIST_OPTIONS" p.git.branchListOptions)
      (arr "GIT_GLOBAL_FLAGS" p.git.globalFlags)
      (arr "GIT_GLOBAL_VALUE_OPTIONS" p.git.globalValueOptions)
      (arr "GIT_GLOBAL_JOINED_OPTIONS" p.git.globalJoinedOptions)
      (arr "GIT_PATCH_OPTIONS" p.git.patchOptions)
      (arr "GIT_PATCH_OPTION_PREFIXES" p.git.patchOptionPrefixes)
      (arr "GIT_SHOW_METADATA_OPTIONS" p.git.showMetadataOptions)
      (arr "GIT_DIFF_METADATA_OPTIONS" p.git.diffMetadataOptions)
      (arr "GIT_LITERAL_PATHSPEC_MAGIC" p.git.literalPathspecMagic)
      (arr "GIT_UNSAFE_PATH_CHARS" p.git.unsafePathChars)
      (arr "BACKLOG_SUBCOMMANDS" p.backlog.subcommands)
      (arr "BACKLOG_ACTIONS" p.backlog.actions)
      (arr "BACKLOG_ALONE" p.backlog.alone)
      (arr "BACKLOG_PROMPTED_OPTIONS" p.backlog.promptedOptions)
    ]
    + "\n";

  # Human-readable form of a list for the lookup text: control characters
  # are shown as words, everything else as it is.
  showItem =
    s:
    if s == "\n" then
      "newline"
    else if s == "\r" then
      "carriage return"
    else
      s;
  showList = list: builtins.concatStringsSep ", " (map showItem list);

  # ALLOW_PATTERNS array text for a list of entries; see mkAllowPatternsFragment.
  mkAllowPatternsFragmentFor = escape: list: ''
    ALLOW_PATTERNS=(
    ${builtins.concatStringsSep "\n" (map (cmd: "  ${escape (mkHookRegex cmd)}") list)}
    )
  '';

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
        " (${
           cmd.proceduralText
             or "procedural: read-only forms only; the hook parses the options itself, see pretooluse-deny-bash.sh"
         })"
      else
        ""
    )
  ) (builtins.filter (cmd: cmd.lookupLine or true) entries);

  inherit allowParams mkParamsFragment;

  # Lists shown in the lookup, rendered from allowParams above so the text
  # and the hook cannot drift apart. Only the sentence structure is typed here;
  # it must stay in step with check_grep_rg_allow's control flow.
  grepRgSummary =
    let
      p = allowParams.grepRg;
      words = showList p.commandWords;
      untrailing = map (s: builtins.replaceStrings [ " " ] [ "" ] s) p.rejectedWords;
    in
    ''
      - ${words}: allowed as a single command, or as `cd <path> && ${builtins.head p.commandWords} ...` (exactly one &&). Rejected anywhere in the command: ${showList p.rejectedSubstrings}, and any & other than that one &&. Also rejected when it looks like it reads secrets. The ${builtins.head p.commandWords} part itself must not contain ${showList untrailing}.
    '';

  # The secret-path limits sentence of the lookup. Generic on purpose: the
  # blocked words and names are not listed.
  secretLimitsText = "Secret-looking paths are blocked for the commands above and for git show, log and diff.";

  # Allowed git forms, from the same lists.
  gitLimitsText =
    let
      g = allowParams.git;
    in
    "Git is allowed only as: git [${showList g.globalFlags}] ${showList g.subcommands}, or git branch / git branch ${showList g.branchListOptions}. Paths that look like secrets or patterns (${showList g.unsafePathChars}) are blocked in git show, log and diff.";

  # Allowed Backlog.md forms, from the same lists. Other forms keep the prompt.
  backlogLimitsText =
    let
      b = allowParams.backlog;
    in
    "Backlog.md is allowed only as: backlog [${showList b.actions}] ..., backlog [${showList b.subcommands}] ..., or backlog [${showList b.alone}] with nothing after it. Any word that selects ${showList b.promptedOptions} keeps the prompt, and so does every other backlog form, including backlog alone.";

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
    "Allowed without approval: ${builtins.concatStringsSep ", " names} (git, grep/rg, backlog: limits in the file)";

  # Generated array fragment, merged into the same generated patterns
  # file as bash-commands-denied.nix's DENY_PATTERNS by the caller (see
  # claude/default.nix and codex/default.nix), so the shared hook script
  # sources one file with both ALLOW_PATTERNS and DENY_PATTERNS defined.
  # `escape` is lib.escapeShellArg, passed in by the caller (this file takes no
  # lib). A regex that holds a single quote stays one literal array element.
  # mkAllowPatternsFragmentFor takes the entries as an argument so a check can
  # render a hostile entry; mkAllowPatternsFragment uses the real ones.
  inherit mkAllowPatternsFragmentFor;
  mkAllowPatternsFragment = escape: mkAllowPatternsFragmentFor escape entries;
}
