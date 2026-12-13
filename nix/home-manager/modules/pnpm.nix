# pnpm global packages, managed during Home Manager activation.
{
  pkgs,
  lib,
  homeDir,
  pnpmPackage,
  ...
}:
let
  pnpmMinimumReleaseAgeHours = 3 * 24;
  pnpmMinimumReleaseAgeMinutes = pnpmMinimumReleaseAgeHours * 60;
  managePnpmGlobals = ../../../scripts/nix/home-manager-pnpm-globals.sh;
in
{
  home.activation.installPnpmPackages = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    DOTFILES_HOME_DIR=${lib.escapeShellArg homeDir} \
      DOTFILES_JQ=${lib.escapeShellArg "${pkgs.jq}/bin/jq"} \
      DOTFILES_NODE=${lib.escapeShellArg "${pnpmPackage.nodejs-slim}/bin/node"} \
      DOTFILES_PNPM=${lib.escapeShellArg "${pnpmPackage}/bin/pnpm"} \
      DOTFILES_PNPM_MINIMUM_RELEASE_AGE_HOURS=${toString pnpmMinimumReleaseAgeHours} \
      DOTFILES_PNPM_MINIMUM_RELEASE_AGE_MINUTES=${toString pnpmMinimumReleaseAgeMinutes} \
      ${pkgs.bash}/bin/bash ${managePnpmGlobals} || {
        rc=$?
        # Contract with the script: exit 3 means a security guard binary
        # (safe-chain / aikido-pnpm) is missing and activation must fail;
        # the script maps every other 3 to 1. Any other failure (registry,
        # network) only warns, so the later steps and the GC root still run.
        if [ "$rc" -eq 3 ]; then
          echo "error: pnpm security guard missing; failing activation" >&2
          exit 1
        fi
        echo "warning: pnpm globals step failed (exit $rc); activation continues" >&2
      }
  '';
}
