# Flake apps (task runner, replaces Makefile nix-* targets)
# This module is imported by flake.nix via flake-parts
#
{ inputs, lib, ... }:
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      isDarwin = lib.hasSuffix "darwin" system;
      isLinux = lib.hasSuffix "linux" system;
      homeProfile = if isDarwin then "macos" else "ubuntu";
      homeManager = lib.getExe inputs.home-manager.packages.${system}.home-manager;
      systemApp = if isDarwin then "switch-darwin" else "switch-tailscale";
      gh = lib.getExe pkgs.gh;
      nix = lib.getExe pkgs.nix;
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
        switch = {
          type = "app";
          program = "${pkgs.writeShellScriptBin "switch" ''
            set -euo pipefail
            if access_token=$(${gh} auth token 2>/dev/null); then
              export NIX_CONFIG="''${NIX_CONFIG-}
            access-tokens = github.com=$access_token"
            fi
            ${homeManager} switch -b backup --flake '.#${homeProfile}' --impure
            ${homeManager} expire-generations '-1 days'
          ''}/bin/switch";
        };

        ${systemApp} = {
          type = "app";
          program = "${pkgs.writeShellScriptBin systemApp ''
            set -euo pipefail

            ${
              if isDarwin then
                ''
                  profile=$(/usr/sbin/scutil --get HostName 2>/dev/null || true)
                  case "$profile" in
                    macos-p|macos-w) ;;
                    *) profile= ;;
                  esac
                  if [[ -z "$profile" || "''${1-}" == --select ]]; then
                    profile=$(printf '%s\n' macos-p macos-w | ${lib.getExe pkgs.fzf} --prompt="Select profile: ")
                  fi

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
            for ((attempt = 1; attempt <= 12; attempt++)); do
              if tailscale_status_error=$(
                ${pkgs.coreutils}/bin/timeout --kill-after=2s 5s \
                  ${pkgs.tailscale}/bin/tailscale status --json 2>&1 >/dev/null
              ); then
                exit 0
              fi
              [ "$attempt" -eq 12 ] || sleep 1
            done
            printf 'tailscaled did not answer the local CLI after 12 attempts\n' >&2
            if [ -n "$tailscale_status_error" ]; then
              printf 'Last tailscale status error: %s\n' "$tailscale_status_error" >&2
            fi
            service_status >&2 || true
            exit 1
          ''}/bin/${systemApp}";
        };

        update = {
          type = "app";
          program = "${pkgs.writeShellScriptBin "update" ''
            set -euo pipefail
            access_token=$(${gh} auth token)
            PANEPALS_GH=${gh} ${config.packages.go-tools}/bin/input-update-panepals
            ${nix} flake update --access-tokens "github.com=$access_token"
          ''}/bin/update";
        };
      }
      // lib.optionalAttrs isDarwin {
        macskk = {
          type = "app";
          program = "${pkgs.writeShellScriptBin "macskk" ''
            export PATH=${pkgs.git}/bin:$PATH
            exec ${config.packages.go-tools}/bin/macskk-maintenance \
              maintain /opt/homebrew/bin/brew ${config.packages.go-tools}/bin/macskk-dictionaries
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
