# Home Manager configurations (standalone, for Linux)
# This module is imported by flake.nix via flake-parts
{
  inputs,
  lib,
  commonNixSettings,
  ...
}:
let
  inherit (inputs) nixpkgs home-manager nix-index-database;
  mkHomeConfiguration =
    {
      system,
      username ? getUsername,
    }:
    let
      pkgs = import nixpkgs {
        localSystem = system;
        config.allowUnfree = true;
      };
    in
    home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      extraSpecialArgs = {
        inherit username inputs;
      };
      modules = [
        nix-index-database.homeModules.nix-index
        (
          {
            pkgs,
            ...
          }:
          {
            nix = {
              # Garbage collection is handled by programs.nh.clean in
              # nix/home-manager/default.nix. Home Manager warns when both
              # programs.nh.clean.enable and nix.gc.automatic are enabled.
              gc = {
                automatic = false;
              };
              settings = commonNixSettings // {
                # Nix store optimisation via hard links (writes to ~/.config/nix/nix.conf)
                # cf. nix-darwin's nix.optimise.automatic in nix-darwin/default.nix
                # NOTE: nix.optimise module does not exist in HM standalone
                auto-optimise-store = true;
              };
            };
            # Linux-specific home-manager settings
            home = {
              # tailscale: CLI + tailscaled binary. The systemd unit that runs
              # tailscaled as root is generated and installed by the `switch`
              # app (nix/flake-parts/modules/apps.nix) on every run, since
              # standalone home-manager cannot manage root-level systemd
              # units directly.
              packages = [ pkgs.tailscale ];
              # Timezone data (not needed on macOS)
              sessionVariables.TZDIR = "${pkgs.tzdata}/share/zoneinfo";
            };
          }
        )
        ../../home-manager
      ];
    };

  # SSM sessions set USER=root even for non-root users (EUID != 0).
  # Fallback chain: LOGNAME -> HOME basename -> USER (least reliable)
  getUsername =
    let
      user = builtins.getEnv "USER";
      logname = builtins.getEnv "LOGNAME";
      home = builtins.getEnv "HOME";
      homeUser = baseNameOf home;
    in
    if logname != "" then
      logname
    else if homeUser != "" && homeUser != "root" then
      homeUser
    else if user != "" then
      user
    else
      abort "Cannot determine username: set LOGNAME environment variable";
in
{
  # Both initial setup and switch use --impure for the host system and username.
  flake.homeConfigurations.ubuntu = mkHomeConfiguration { system = builtins.currentSystem; };

  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
      let
        configuration = mkHomeConfiguration {
          system = "aarch64-linux";
          username = "flake-check";
        };
      in
      {
        checks.homeConfigurations-ubuntu-config =
          pkgs.runCommandLocal "check-homeConfigurations-ubuntu-config"
            {
              checkedDrvPath = builtins.unsafeDiscardStringContext configuration.activationPackage.drvPath;
            }
            ''
              printf '%s\n' "$checkedDrvPath" >"$out"
            '';
      }
    );
}
