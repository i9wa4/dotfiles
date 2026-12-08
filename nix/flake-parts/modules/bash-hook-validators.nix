# Runs the Bash hook validators in `nix flake check` (and so in CI).
#
# - validate-pretooluse-deny-bash.sh needs only bash, jq and git; it reads the
#   rendered parameter lists (params-fragment) through RENDERED_DIR as well.
# - validate-allowed-bash-lookup.sh normally calls `nix eval`, which cannot run
#   inside a check sandbox. Here Nix renders the values it needs (the lookup
#   file, the patterns file, the summary line, the entry list and escaped
#   hostile values) and passes them in through RENDERED_DIR.
{ lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      denied = import ../../home-manager/agents/shared/bash-commands-denied.nix { inherit pkgs; };
      allowed = import ../../home-manager/agents/shared/bash-commands-allowed.nix { };

      # Same hostile text as the validator; @MARKER@ stands for its temp dir.
      hostile = "it's $(touch @MARKER@/should-not-exist) `touch @MARKER@/should-not-exist` x";

      rendered = pkgs.linkFarm "bash-hook-validators-rendered" [
        {
          name = "lookup";
          path = denied.claudeCode.lookupFile;
        }
        {
          name = "patterns";
          path = denied.claudeCode.patternsFile;
        }
        {
          name = "summary";
          path = pkgs.writeText "summary" allowed.denialSummaryLine;
        }
        {
          name = "entries";
          path = pkgs.writeText "entries" (builtins.toJSON (map (cmd: cmd.argv) allowed.entries));
        }
        {
          name = "escaped-hostile";
          path = pkgs.writeText "escaped-hostile" (lib.escapeShellArg hostile);
        }
        {
          name = "allow-fragment-hostile";
          path = pkgs.writeText "allow-fragment-hostile" (
            allowed.mkAllowPatternsFragmentFor lib.escapeShellArg [
              {
                argv = [ "it's" ];
                note = "test entry";
              }
            ]
          );
        }
        {
          name = "params-json";
          path = pkgs.writeText "params-json" (builtins.toJSON allowed.allowParams);
        }
        {
          name = "params-fragment";
          path = pkgs.writeText "params-fragment" (allowed.mkParamsFragment lib.escapeShellArg);
        }
        {
          name = "escaped-regex";
          path = pkgs.writeText "escaped-regex" (lib.escapeShellArg "^it's([[:space:]]|$)");
        }
      ];
    in
    {
      checks.bash-hook-validators =
        pkgs.runCommand "bash-hook-validators"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.gnused
              pkgs.git
              pkgs.jq
            ];
            RENDERED_DIR = rendered;
          }
          ''
            # The validators find the hook through their own location.
            repo=$PWD/repo
            mkdir -p "$repo/scripts/validation" "$repo/nix/home-manager/agents/scripts"
            cp ${../../../scripts/validation/validate-pretooluse-deny-bash.sh} "$repo/scripts/validation/validate-pretooluse-deny-bash.sh"
            cp ${../../../scripts/validation/validate-allowed-bash-lookup.sh} "$repo/scripts/validation/validate-allowed-bash-lookup.sh"
            cp ${../../home-manager/agents/scripts/pretooluse-deny-bash.sh} "$repo/nix/home-manager/agents/scripts/pretooluse-deny-bash.sh"

            export HOME=$PWD/home
            mkdir -p "$HOME"
            export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

            bash "$repo/scripts/validation/validate-pretooluse-deny-bash.sh"
            bash "$repo/scripts/validation/validate-allowed-bash-lookup.sh"
            touch "$out"
          '';
    };
}
