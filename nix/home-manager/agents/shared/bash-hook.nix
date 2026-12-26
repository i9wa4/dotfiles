{ pkgs, scriptsDir }:
let
  guard = pkgs.callPackage ../../../packages/shell-guard.nix { };
in
pkgs.writeShellScript "check-bash" ''
  # A syntax pass only continues to the existing policy. Treat startup
  # errors like a rejection so neither client sees a non-blocking failure.
  event=$(${pkgs.coreutils}/bin/cat) || exit 2
  ${guard}/bin/shell-guard <<<"$event" || exit 2
  ${pkgs.bash}/bin/bash ${scriptsDir}/pretooluse-deny-bash.sh <<<"$event" || exit 2
''
