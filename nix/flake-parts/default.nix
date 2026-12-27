{ inputs, ... }:
let
  # Shared nix.settings for darwin and ubuntu (buffer, ttl)
  # NOTE: substituters/keys are in flake.nix nixConfig (SSOT)
  commonNixSettings = {
    accept-flake-config = true;
    download-buffer-size = 128 * 1024 * 1024; # 128 MiB
    tarball-ttl = 60 * 60 * 24; # 1 day
  };
in
{
  _module.args = { inherit commonNixSettings; };

  imports = [
    inputs.git-hooks.flakeModule
    inputs.treefmt-nix.flakeModule
    ./modules/apps.nix
    ./modules/bash-hook-validators.nix
    ./modules/pre-commit.nix
    ./modules/treefmt.nix
    ./modules/darwin.nix
    ./modules/ubuntu.nix
  ];

  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    {
      checks.embedded-shell =
        pkgs.runCommand "embedded-shell"
          {
            nativeBuildInputs = [
              pkgs.python3
              pkgs.shellcheck
              pkgs.shfmt
              pkgs.zsh
            ];
          }
          ''
            python3 ${../../audit-shell.in} ${../..}
            touch "$out"
          '';
      checks.go-tools = config.packages.go-tools;
      packages = {
        go-tools = pkgs.callPackage ../packages/go-tools.nix { };
        inherit (pkgs) gh-actions-lock;
        inherit (inputs.nix-overlay.packages.${system}) waza;
      };
    };
}
