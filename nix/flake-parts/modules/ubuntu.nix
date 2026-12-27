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
          let
            fixture =
              (home-manager.lib.homeManagerConfiguration {
                inherit pkgs;
                extraSpecialArgs = { inherit inputs; };
                modules = [
                  ../../home-manager/agents/shared/agent-skills.nix
                  {
                    home = {
                      username = "fixture";
                      homeDirectory = "/home/fixture";
                      stateVersion = "25.11";
                    };
                    i9wa4.agentSkills.extraSources.promoted = {
                      path = inputs.hashicorp-agent-skills;
                      subdir = "plugins/terraform/skills";
                    };
                  }
                ];
              }).config;
          in
          pkgs.runCommandLocal "check-homeConfigurations-${hostname}-config"
            {
              checkedActivationPackageName = configuration.activationPackage.name;
              checkedPackageCount = toString (builtins.length configuration.config.home.packages);
              checkedUsername = configuration.config.home.username;
            }
            ''
              export HOME_MANAGER_BACKUP_EXT=backup
              newGenPath="$PWD/gen"
              mkdir "$newGenPath"
              ln -s ${fixture.home-files} "$newGenPath/home-files"
              _i() { echo "$@"; }
              for mode in fresh existing repeat; do
                if [ "$mode" != repeat ]; then export HOME="$PWD/$mode"; fi
                mkdir -p "$HOME"
                if [ "$mode" = existing ]; then
                  mkdir -p "$HOME/.codex/skills/.system" "$HOME/.claude/skills" "$HOME/.local/share/skills"
                  touch "$HOME/.codex/skills/.system/keep" "$HOME/.claude/skills/old" "$HOME/.local/share/skills/old"
                  mkdir -p "$HOME/.codex/skills/manual" "$HOME/.claude/skills.backup" "$HOME/.local/share/skills.backup"
                  touch "$HOME/.codex/skills/manual/SKILL.md" "$HOME/.claude/skills.backup/keep"
                  ln -s "$HOME/.claude/skills.backup" "$HOME/.codex/skills/manual-link"
                  ln -s ${inputs.panepals}/skills "$HOME/.codex/skills/technical-writing"
                fi
                ${fixture.home.activation.checkLinkTargets.data}
                run() { "$@"; }
                ${fixture.home.activation.cleanSkillDirectories.data}
                ${fixture.home.activation.linkGeneration.data}
                test -f "$HOME/.claude/skills/technical-writing/SKILL.md"
                test -f "$HOME/.claude/skills/avoid-ai-writing/LICENSE"
                test -f "$HOME/.claude/skills/terraform-style-guide/SKILL.md"
                test -f "$HOME/.local/share/skills/terraform-style-guide/SKILL.md"
                test ! -e "$HOME/.codex/skills/terraform-style-guide"
                test -f "$HOME/.codex/skills/technical-writing/SKILL.md"
                grep 'allow_implicit_invocation: true' "$HOME/.codex/skills/avoid-ai-writing/agents/openai.yaml"
                if [ "$mode" != fresh ]; then
                  test -f "$HOME/.codex/skills/.system/keep"
                  test -f "$HOME/.claude/skills.backup/keep"
                  test ! -e "$HOME/.codex/skills/manual"
                  test ! -L "$HOME/.codex/skills/manual-link"
                  test ! -e "$HOME/.claude/skills/old"
                  test ! -e "$HOME/.local/share/skills/old"
                fi
                echo "Skill links OK for $mode"
              done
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
