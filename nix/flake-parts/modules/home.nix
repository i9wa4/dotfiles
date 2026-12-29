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
          lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
            nix = {
              # Garbage collection is handled by programs.nh.clean in
              # nix/home-manager/default.nix. Home Manager warns when both
              # programs.nh.clean.enable and nix.gc.automatic are enabled.
              gc = {
                automatic = false;
              };
              settings = commonNixSettings // {
                auto-optimise-store = true;
              };
            };
            # Linux-specific home-manager settings
            home = {
              # tailscale: CLI + tailscaled binary. The systemd unit that runs
              # tailscaled as root is generated and installed by the `switch-ubuntu`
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
  flake.homeConfigurations = {
    macos = mkHomeConfiguration { system = "aarch64-darwin"; };
    ubuntu = mkHomeConfiguration { system = builtins.currentSystem; };
  };

  perSystem =
    { pkgs, system, ... }:
    let
      configuration = mkHomeConfiguration {
        inherit system;
        username = "flake-check";
      };
    in
    {
      checks.tmux-session-naming =
        pkgs.runCommandLocal "check-tmux-session-naming"
          {
            nativeBuildInputs = [
              pkgs.zsh
              pkgs.git
              pkgs.jq
            ];
          }
          ''
            zsh -f ${../../../tests/tmux-session.zsh} ${../../../config/zsh} ${../../../tests/tmux-workspace-names.json}
            touch "$out"
          '';

      checks.home-config =
        pkgs.runCommandLocal "check-home-config"
          {
            checkedDrvPath = builtins.unsafeDiscardStringContext configuration.activationPackage.drvPath;
          }
          ''
            printf '%s\n' "$checkedDrvPath" >"$out"
          '';
    };
}
