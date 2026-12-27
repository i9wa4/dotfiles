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
      pkgs,
      system,
      ...
    }:
    {
      checks.tmux-label =
        pkgs.runCommand "test-tmux-label"
          {
            nativeBuildInputs = [ pkgs.tmux ];
          }
          ''
            export HOME=$PWD LANG=C.UTF-8 LC_ALL=C.UTF-8
            set -x
            mkdir -p .config
            touch .config/tmux-plugins.conf
            tmux -S "$PWD/test.sock" -f /dev/null new-session -d -x 120 -y 25 'sleep 120'
            t() { tmux -S "$PWD/test.sock" "$@"; }
            trap 't kill-server' EXIT
            t source-file ${../../config/tmux/tmux.conf}
            t show-options -gwv pane-border-format
            t show-options -gv @pane-label
            t select-pane -T 'Test title'
            t set-option -p @panepals_role builder
            t display-message -p '#{pane_width} #{@panepals_role} #{pane_title} #{E:@pane-label} #{E:pane-border-format}'
            t display-message -p '#{E:pane-border-format}' | tee /dev/stderr | grep -E '> .*\[builder\].*│ Test title >'
            t set-option -pu @panepals_role
            t display-message -p '#{E:pane-border-format}' | tee /dev/stderr | grep -E '> .*│ Test title >'
            touch "$out"
          '';
      packages = {
        go-tools = pkgs.callPackage ../packages/go-tools.nix { };
        inherit (pkgs) gh-actions-lock;
        inherit (inputs.nix-overlay.packages.${system}) waza;
      };
    };
}
