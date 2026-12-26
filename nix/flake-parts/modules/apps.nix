# Flake apps (task runner, replaces Makefile nix-* targets)
# This module is imported by flake.nix via flake-parts
#
# Usage (quote .#name for zsh):
#   nix run '.#switch'       -- rebuild and activate configuration
#                               (Linux expires Home Manager generations older than 1 day;
#                                macOS expires system generations older than 1 day)
#   nix run '.#update'       -- update flake inputs; preserve an exact PanePals candidate commit
#   nix run '.#apt-upgrade'  -- apt-get update && upgrade (Linux only)
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      system,
      ...
    }:
    let
      isDarwin = lib.hasSuffix "darwin" system;
      isLinux = lib.hasSuffix "linux" system;
      gh = lib.getExe pkgs.gh;
      nix = lib.getExe pkgs.nix;
      panepalsUpdateScript = ./../../../scripts/nix/input-update-panepals.sh;
      tailscaledLabel = "com.tailscale.tailscaled";

      # Standalone Home Manager cannot install a root systemd unit.
      tailscaledUnit = pkgs.writeText "tailscaled.service" ''
        [Unit]
        Description=Tailscale node agent
        Documentation=https://tailscale.com/kb/
        Wants=network-pre.target
        After=network-pre.target NetworkManager.service systemd-resolved.service
        StartLimitIntervalSec=0

        [Service]
        ExecStart=${pkgs.tailscale}/bin/tailscaled --state=/var/lib/tailscale/tailscaled.state --socket=/run/tailscale/tailscaled.sock
        ExecStopPost=${pkgs.tailscale}/bin/tailscaled --cleanup
        Restart=on-failure
        RuntimeDirectory=tailscale
        RuntimeDirectoryMode=0755
        StateDirectory=tailscale
        StateDirectoryMode=0700
        CacheDirectory=tailscale
        CacheDirectoryMode=0750
        Type=notify

        [Install]
        WantedBy=multi-user.target
      '';
    in
    {
      apps = {
        # What: Rebuild and activate the current machine configuration, then expire old generations without post-switch store GC.
        # When: Run after changing dotfiles, Home Manager modules, or nix-darwin modules.
        # Example: nix run '.#switch'
        switch = {
          type = "app";
          program = "${pkgs.writeShellScriptBin "switch" ''
            set -euo pipefail

            ${
              if isDarwin then
                ''
                  profile=$(echo -e "macos-p\nmacos-w" | ${lib.getExe pkgs.fzf} --prompt="Select profile: ")

                  sudo -H darwin-rebuild switch --impure --flake ".#$profile"
                  sudo -H ${pkgs.nix}/bin/nix-env --profile /nix/var/nix/profiles/system --delete-generations 1d

                  service_status() { sudo launchctl print system/${tailscaledLabel}; }
                  sudo launchctl enable system/${tailscaledLabel}
                  if ! service_status >/dev/null 2>&1; then
                    sudo launchctl bootstrap system /Library/LaunchDaemons/${tailscaledLabel}.plist
                  fi
                  # Without -k, kickstart leaves a running daemon alone.
                  sudo launchctl kickstart system/${tailscaledLabel}
                ''
              else
                ''
                  access_token=$(${lib.getExe pkgs.gh} auth token)
                  nix run --access-tokens "github.com=$access_token" \
                    home-manager -- switch -b backup --flake '.#ubuntu' --impure
                  nix run --access-tokens "github.com=$access_token" \
                    home-manager -- expire-generations '-1 days'

                  service_status() { sudo systemctl status --no-pager tailscaled; }
                  unit=/etc/systemd/system/tailscaled.service
                  action=start
                  if ! cmp -s ${tailscaledUnit} "$unit"; then
                    sudo install -m644 ${tailscaledUnit} "$unit"
                    sudo systemctl daemon-reload
                    action=restart
                  fi
                  sudo systemctl enable tailscaled
                  sudo systemctl "$action" tailscaled
                  sudo systemctl is-active --quiet tailscaled
                ''
            }

            # Registration is not readiness: the wrapper may still be
            # waiting for /nix/store, or tailscaled may have exited.
            tailscale_ready=false
            tailscale_status_error=
            for (( attempt = 1; attempt <= 12; attempt++ )); do
              if tailscale_status_error=$(
                ${pkgs.coreutils}/bin/timeout --kill-after=2s 5s \
                  ${pkgs.tailscale}/bin/tailscale status --json 2>&1 >/dev/null
              ); then
                tailscale_ready=true
                break
              fi
              [ "$attempt" -eq 12 ] || sleep 1
            done
            if [ "$tailscale_ready" != true ]; then
              printf 'tailscaled did not answer the local CLI after 12 attempts\n' >&2
              if [ -n "$tailscale_status_error" ]; then
                printf 'Last tailscale status error: %s\n' "$tailscale_status_error" >&2
              fi
              service_status >&2 || true
              exit 1
            fi
          ''}/bin/switch";
        };

        update = {
          type = "app";
          program = "${pkgs.writeShellScriptBin "update" ''
            set -euo pipefail
            access_token=$(${gh} auth token)
            PANEPALS_GH=${gh} PANEPALS_JQ=${lib.getExe pkgs.jq} PANEPALS_PYTHON=${lib.getExe pkgs.python3} \
              ${pkgs.bash}/bin/bash ${panepalsUpdateScript}
            ${nix} flake update --access-tokens "github.com=$access_token"
          ''}/bin/update";
        };
      }
      // lib.optionalAttrs isDarwin {
        macskk = {
          type = "app";
          program = "${pkgs.writeShellScriptBin "macskk" ''
            export PATH=${
              lib.makeBinPath [
                pkgs.git
                pkgs.coreutils
              ]
            }:$PATH
            exec ${pkgs.bash}/bin/bash ${../../../scripts/nix/macskk-maintenance.sh} \
              maintain /opt/homebrew/bin/brew ${../../../scripts/nix/macskk-dictionaries.sh}
          ''}/bin/macskk";
        };
      }
      // lib.optionalAttrs isLinux {
        apt-upgrade = {
          type = "app";
          program = "${pkgs.writeShellScriptBin "apt-upgrade" ''
            set -euo pipefail
            sudo apt-get update
            sudo apt-get upgrade -y
            sudo apt-get upgrade ca-certificates
          ''}/bin/apt-upgrade";
        };

      };
    };
}
