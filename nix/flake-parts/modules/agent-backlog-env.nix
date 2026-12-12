# Checks the agents' Backlog.md environment (shared/backlog-env.nix).
#
# It checks the SOURCE attribute set, evaluated for an example home directory,
# and that both agent modules take their environment from it. It does not read
# the generated Claude Code settings or Codex config: those only exist inside a
# built activation package, which a sandboxed check cannot build.
#
# It fails when BACKLOG_CWD or PANEPALS_BACKLOG_ROOT is missing, when the two
# differ, when either is not <home>/backlog, or when another variable appears.
{ lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      home = "/home/example";
      backlogEnv = import ../../home-manager/agents/shared/backlog-env.nix { homeDir = home; };
      inherit (backlogEnv) env;
      names = [
        "BACKLOG_CWD"
        "PANEPALS_BACKLOG_ROOT"
      ];
      present = lib.all (n: env ? ${n}) names;
      problems =
        map (n: "${n} is missing") (lib.filter (n: !(env ? ${n})) names)
        ++ lib.optional (
          present && env.BACKLOG_CWD != env.PANEPALS_BACKLOG_ROOT
        ) "BACKLOG_CWD (${env.BACKLOG_CWD}) and PANEPALS_BACKLOG_ROOT (${env.PANEPALS_BACKLOG_ROOT}) differ"
        ++ lib.optional (
          present && env.BACKLOG_CWD != "${home}/backlog"
        ) "BACKLOG_CWD is not <home>/backlog: ${env.BACKLOG_CWD}"
        ++ lib.optional (
          builtins.attrNames env != lib.sort lib.lessThan names
        ) "the environment has other variables than ${lib.concatStringsSep " and " names}";
    in
    {
      checks.agent-backlog-env =
        pkgs.runCommand "agent-backlog-env"
          {
            nativeBuildInputs = [ pkgs.gnugrep ];
          }
          ''
            ${lib.optionalString (problems != [ ]) ''
              printf 'not ok - agent backlog environment: %s\n' ${lib.escapeShellArgs problems} >&2
              exit 1
            ''}
            # Both agent modules must take the environment from the shared file.
            for module in ${../../home-manager/agents/claude/default.nix} ${../../home-manager/agents/codex/default.nix}; do
              grep -q 'shared/backlog-env.nix' "$module" || { echo "not ok - $module does not import backlog-env.nix" >&2; exit 1; }
              grep -q 'backlogEnv.env' "$module" || { echo "not ok - $module does not use backlogEnv.env" >&2; exit 1; }
            done
            echo "ok - BACKLOG_CWD and PANEPALS_BACKLOG_ROOT carry the same path; both agent modules use it"
            touch "$out"
          '';
    };
}
