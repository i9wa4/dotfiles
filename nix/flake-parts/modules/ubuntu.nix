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
      username ? getUsername,
    }:
    let
      system = "x86_64-linux";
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

  homeConfigurations = {
    ubuntu = mkHomeConfiguration { };
  };

  homeCheckConfigurations = {
    ubuntu = mkHomeConfiguration { username = "flake-check"; };
  };
in
{
  # home-manager switch --flake '.#ubuntu' --impure
  # For Ubuntu (standalone home-manager without nix-darwin)
  flake.homeConfigurations = homeConfigurations;

  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") (
      let
        mkHomeCheck =
          hostname: configuration:
          pkgs.runCommandLocal "check-homeConfigurations-${hostname}-config"
            {
              checkedActivationPackageName = configuration.activationPackage.name;
              checkedPackageCount = toString (builtins.length configuration.config.home.packages);
              claude = configuration.config.home.file.".claude/skills".source;
              codex = configuration.config.home.file.".codex/skills/avoid-ai-writing".source;
              refs = configuration.config.home.file.".local/share/skills".source;
              checkedUsername = configuration.config.home.username;
            }
            ''
              test -f "$claude/technical-writing/SKILL.md"
              test -f "$claude/avoid-ai-writing/LICENSE"
              test -f "$refs/terraform-style-guide/SKILL.md"
              grep 'allow_implicit_invocation: true' "$codex/agents/openai.yaml"
              printf '%s\n' "$checkedActivationPackageName" "$checkedPackageCount" "$checkedUsername" >"$out"
            '';
      in
      {
        checks = lib.mapAttrs' (
          hostname: configuration:
          lib.nameValuePair "homeConfigurations-${hostname}-config" (mkHomeCheck hostname configuration)
        ) homeCheckConfigurations;
      }
    );
}
