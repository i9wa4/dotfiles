# Exercise the installed entry point and Nix policy, without running any input.
{ lib, ... }:
{
  perSystem =
    { config, pkgs, ... }:
    let
      policy = import ../../home-manager/agents/shared/bash-policy.nix { inherit pkgs; };
      hook = import ../../home-manager/agents/shared/bash-hook.nix {
        inherit pkgs;
        # Only the guard is invoked by the hook. Keep the full package for switch.
        guard = config.packages.go-tools.overrideAttrs {
          subPackages = [ "shell-guard" ];
          preCheck = "go vet ./shell-guard";
          postInstall = "";
        };
        scriptsDir = "$PWD/fixture";
        deadline = "2s";
      };
      inherit (lib.head (lib.head hook).hooks) command;
    in
    {
      packages.bash-hook-validators =
        pkgs.runCommand "bash-hook-validators" { nativeBuildInputs = [ pkgs.jq ]; }
          ''
            check() {
              status=0
              ${command} <<<"$(jq -cn --arg cmd "$2" '{tool_input:{command:$cmd}}')" >result || status=$?
              test "$status" = "$1"
              if [ "$#" = 2 ]; then
                test ! -s result
              else
                jq -e --arg hint "$3" '.hookSpecificOutput |
                  .permissionDecision == "deny" and (.permissionDecisionReason | contains($hint))' result
              fi
            }

            # Missing, malformed and stalled policy reads must all block.
            mkdir fixture
            check 2 pwd
            echo '{}' >fixture/policy.json
            check 2 pwd
            rm fixture/policy.json
            mkfifo fixture/policy.json
            check 2 pwd
            rm fixture/policy.json
            cp ${policy.scriptsDir}/* fixture/

            for cmd in pwd 'git status' 'rg foo src' 'panepals help'; do
              check 0 "$cmd"
            done
            for cmd in 'task list' 'task view' 'task create' 'task edit' search 'board view'; do
              check 0 "backlog $cmd" 'panepals execute-heredoc'
            done
            check 2 'pwd && ls'
            check 0 'bash -c "pwd && ls"' 'panepals execute-heredoc'
            check 0 'git push' 'pushing is denied'
            check 0 'git commit -m "hello" --amend' 'amend is denied'
            check 0 'cat .env' 'Sensitive path'
            check 0 'command panepals send-heredoc' 'help send-heredoc'
            check 0 'gh issue list' 'allowed-bash-commands.txt'
            jq -r '.allow[]' fixture/policy.json | while read -r entry; do
              grep -Fq -- "$entry" fixture/allowed-bash-commands.txt
            done
            touch "$out"
          '';
    };
}
