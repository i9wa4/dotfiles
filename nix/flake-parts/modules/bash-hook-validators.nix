# Render the policy and test inputs once for both Bash validators.
{ lib, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      denied = import ../../home-manager/agents/shared/bash-commands-denied.nix { inherit pkgs; };
      allowed = import ../../home-manager/agents/shared/bash-commands-allowed.nix { };

      # Run the actual client entry point against a disposable policy directory.
      hook = import ../../home-manager/agents/shared/bash-hook.nix {
        inherit pkgs;
        scriptsDir = "$PWD/fixture";
        deadline = "2s";
      };
      inherit (lib.head (lib.head hook).hooks) command;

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
            mkdir fixture
            input='{"tool_input":{"command":"pwd"}}'
            expect_block() {
              status=0
              ${command} <<<"$1" >result || status=$?
              test "$status" = 2
              test ! -s result
            }

            # Missing policy, then a stalled policy, then the real policy.
            expect_block "$input"
            echo 'touch started; exec sleep 10' >fixture/pretooluse-deny-bash.sh
            expect_block "$input"
            test -e started
            cp "$repo/nix/home-manager/agents/scripts/pretooluse-deny-bash.sh" fixture/
            cp "$RENDERED_DIR/patterns" fixture/deny-bash-patterns.sh
            ${command} <<<"$input" >result
            test ! -s result
            for cmd in 'pwd && ls' 'pwd || ls' 'cat file | sort | uniq -c' 'pwd; ls' 'pwd &'; do
              expect_block "$(jq -cn --arg cmd "$cmd" '{tool_input:{command:$cmd}}')"
            done
            expect_block '{"tool_input":{"command":"cat <<EOF | head -n 1\nbody\nEOF"}}'
            expect_block '{"tool_input":{"command":"echo ok\ncat <<EOF\nbody\nEOF"}}'
            ${command} <<<'{"tool_input":{"command":"bash -c \"pwd && ls\""}}' >result
            jq -e '.hookSpecificOutput.permissionDecision == "deny"' result
            ${command} <<<'{"tool_input":{"command":"git push"}}' >result
            jq -e '.hookSpecificOutput.permissionDecision == "deny"' result

            touch "$out"
          '';
    };
}
