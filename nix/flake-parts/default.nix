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
            mkdir -p .config bin
            touch .config/tmux-plugins.conf
            export PATH=$PWD/bin:$PATH
            for cmd in repo-status system-load panepals; do
              printf '#!/bin/sh\necho %s\n' "$cmd" >"bin/$cmd"
              chmod +x "bin/$cmd"
            done
            export TERM=xterm-256color
            t() { tmux -S "$HOME/test.sock" "$@"; }
            outer() { tmux -S "$HOME/outer.sock" "$@"; }
            t -f /dev/null new-session -d -s dotfiles -x 96 -y 25 'sleep 120'
            trap 'outer kill-server || true; t kill-server' EXIT
            t source-file ${../../config/tmux/tmux.conf}
            t set -g status-interval 1
            t new-window -d 'sleep 120'
            t new-window -d 'sleep 120'
            t select-pane -T 'Test title'
            t set-option -p @panepals_role builder
            t display-message -p '#{E:pane-border-format}' | grep -E '> %0 \[builder\] [^ ]+ │ Test title >'
            t set-option -pu @panepals_role
            t display-message -p '#{E:pane-border-format}' | grep -E '> %0 [^ ]+ │ Test title >'
            outer -f /dev/null new-session -d -x 96 -y 25 'env -u TMUX -u TMUX_PANE tmux -S "$HOME/test.sock" attach -t dotfiles'
            sleep 4
            t display-message -p '#{T:status-left} #{E:@windows}'
            outer capture-pane -p | head -4 | tee rows
            t set -g status-format[0] '#[align=left]#{T:status-left}#[align=right]#{T:status-right}'
            t set -g status-format[1] '#[align=left]#{W:#{T:window-status-format}#{?loop_last_flag,, },#{T:window-status-current-format}#{?loop_last_flag,, }}#[align=right]#{E:@panepals-status}'
            sleep 2
            outer capture-pane -p | head -4
            sed -n 1p rows | grep -E '\[0\] dotfiles +repo-status system-load'
            sed -n 2p rows | grep -E '\[ \*0  \] \[  1  \] \[  2  \] +panepals'
            outer resize-window -x 46 -y 25
            sleep 2
            outer capture-pane -p | head -4
            touch "$out"
          '';
      packages = {
        go-tools = pkgs.callPackage ../packages/go-tools.nix { };
        inherit (pkgs) gh-actions-lock;
        inherit (inputs.nix-overlay.packages.${system}) waza;
      };
    };
}
