# Darwin configurations (macOS)
# This module is imported by flake.nix via flake-parts
{
  inputs,
  lib,
  commonNixSettings,
  ...
}:
let
  inherit (inputs) nix-darwin home-manager nix-index-database;
  homebrewTaps = [
    "asmvik/formulae"
  ];
  commonHomebrewBrews = [
    "asmvik/formulae/skhd"
    "ca-certificates"
    "macmon"
    "mise"
    "podman"
    "podman-compose"
  ];
  commonHomebrewCasks = [
    "drawio"
    "kitty"
    {
      name = "macskk";
      # Also protect the first installation; unchanged installations are pinned
      # before Bundle runs by the activation preflight below.
      postinstall = "HOMEBREW_NO_AUTO_UPDATE=1 /opt/homebrew/bin/brew pin --cask macskk";
    }
    "zoom"
  ];
  darwinHosts = {
    "macos-p" = {
      brews = commonHomebrewBrews ++ [ "clamav" ];
      casks = commonHomebrewCasks;
    };
    "macos-w" = {
      casks = commonHomebrewCasks ++ [ "openvpn-connect" ];
    };
  };
  skhdConfig = ''
    # App switching: Alt + Number
    alt - 1 : open -a "kitty"
    alt - 2 : open -a "Google Chrome"
  '';

  # Helper to get username from environment
  # SUDO_USER is automatically set by sudo to the original username
  getUsernameFromSudo = throw "Must run with sudo (SUDO_USER not set). Run: sudo darwin-rebuild switch --flake '.#<hostname>' --impure";
  getUsername =
    let
      sudoUser = builtins.getEnv "SUDO_USER";
    in
    if sudoUser != "" then sudoUser else getUsernameFromSudo;

  # Helper to create darwin configurations
  # All host-specific config is inlined via parameters (no hosts/ directory needed)
  mkDarwinConfiguration =
    {
      hostname,
      username ? getUsername,
      system ? "aarch64-darwin",
      taps ? homebrewTaps,
      brews ? commonHomebrewBrews,
      casks ? [ ],
    }:
    nix-darwin.lib.darwinSystem {
      inherit system;
      specialArgs = {
        inherit
          username
          inputs
          commonNixSettings
          ;
      };
      modules = [
        ../../nix-darwin
        home-manager.darwinModules.home-manager
        nix-index-database.darwinModules.nix-index
        {
          # Host identification
          networking.hostName = hostname;

          # Homebrew-managed macOS tools and GUI apps.
          # Refresh Homebrew metadata during activation, then upgrade outdated
          # managed formulae and Mac App Store apps during switch. Upgrades can
          # change dependency resolution; cleanup below removes undeclared
          # formulae and casks.
          homebrew = {
            enable = true;
            inherit
              taps
              brews
              casks
              ;
            onActivation = {
              autoUpdate = true;
              upgrade = true;
              # Remove Homebrew packages and casks not declared in this module
              # during `nix run '.#switch'`.
              cleanup = "uninstall";
            };
            # Google Chrome updates itself, so Homebrew keeps it pinned and
            # skips it during upgrades. The pinned nix-darwin revision has no
            # per-cask pin option, so declare the cask here.
            extraConfig = ''
              cask "google-chrome", pin: true
            '';
          };

          # Homebrew requires explicit trust for non-official taps when tap
          # trust is enforced. Run this before nix-darwin's Homebrew Bundle
          # activation.
          system.activationScripts.extraActivation.text = lib.mkAfter ''
            if [ -x /opt/homebrew/bin/brew ]; then
              if ! sudo \
                --user=${lib.escapeShellArg username} \
                --set-home \
                env PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
                /bin/bash ${../../../scripts/nix/macskk-maintenance.sh} pin-existing /opt/homebrew/bin/brew; then
                echo >&2 "macSKK pin preflight failed; refusing an unprotected Homebrew Bundle run"
                exit 1
              fi
              echo >&2 "trusting Homebrew taps..."
              ${lib.concatMapStringsSep "\n" (tap: ''
                sudo \
                  --user=${lib.escapeShellArg username} \
                  --set-home \
                  env HOMEBREW_NO_AUTO_UPDATE=1 PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
                  /opt/homebrew/bin/brew tap ${lib.escapeShellArg tap} >/dev/null
                sudo \
                  --user=${lib.escapeShellArg username} \
                  --set-home \
                  env HOMEBREW_NO_AUTO_UPDATE=1 PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
                  /opt/homebrew/bin/brew trust --tap ${lib.escapeShellArg tap} >/dev/null
              '') taps}
            fi
          '';

          # skhd: hotkey daemon for app switching.
          #
          # Run the Homebrew binary from a stable path. When skhd is launched
          # directly from the Nix store, nixpkgs updates can change the
          # executable path and make macOS TCC ask for Accessibility permission
          # again.
          #
          # If Accessibility must be granted manually, add the resolved Cellar
          # binary (for example `/opt/homebrew/Cellar/skhd/<version>/bin/skhd`)
          # instead of the `/opt/homebrew/bin/skhd` symlink. A Homebrew skhd
          # version upgrade may still require granting the new Cellar binary
          # once, but regular Nix updates will no longer rotate the executable
          # path.
          environment.etc."skhdrc".text = skhdConfig;
          launchd.user.agents.skhd = {
            serviceConfig = {
              ProgramArguments = [
                "/opt/homebrew/bin/skhd"
                "-c"
                "/etc/skhdrc"
              ];
              KeepAlive = true;
              RunAtLoad = true;
              ProcessType = "Interactive";
              EnvironmentVariables = {
                PATH = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin";
              };
            };
          };

          # Home Manager integration
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            backupFileExtension = "backup";
            extraSpecialArgs = {
              inherit username inputs;
            };
            users.${username} =
              {
                pkgs,
                lib,
                config,
                ...
              }:
              {
                imports = [
                  nix-index-database.homeModules.nix-index
                  ../../home-manager
                ];
                # Darwin-specific cleanup (.DS_Store)
                home.activation.cleanDarwinFiles =
                  let
                    fd = "${pkgs.fd}/bin/fd";
                    homeDir = config.home.homeDirectory;
                    ghqRoot = "${homeDir}/ghq";
                  in
                  lib.hm.dag.entryAfter [ "writeBoundary" ] ''
                    ${fd} ".DS_Store" ${ghqRoot} --hidden --no-ignore | xargs rm -f || true
                  '';
                # NOTE: macSKK loads file dictionaries from its sandboxed Documents/Dictionaries path.
                # NOTE: Dictionaries are installed once; existing files are left untouched.
                home.activation.setupMacSkkDict =
                  let
                    git = "${pkgs.git}/bin/git";
                  in
                  lib.hm.dag.entryAfter [ "writeBoundary" ] ''
                    # Never abort activation: the generated activate script runs under `set -eu`,
                    # so a failed clone or an unwritable destination must warn and continue.
                    # Everything runs in a subshell (errexit is off inside it because it is the
                    # left side of `||`), so every future step here needs an explicit
                    # `|| { warn; exit 0; }` check. Retried on the next activation.
                    (
                      macSkkDir="$HOME/Library/Containers/net.mtgto.inputmethod.macSKK/Data/Documents/Dictionaries"
                      mkdir -p "$macSkkDir" || {
                        echo "warning: macSKK: cannot create $macSkkDir; skipping dictionary setup" >&2
                        exit 0
                      }

                      missing=()
                      for dict in SKK-JISYO.L SKK-JISYO.jinmei SKK-JISYO.assoc SKK-JISYO.emoji.utf8; do
                        [[ -f "$macSkkDir/$dict" ]] || missing+=("$dict")
                      done

                      if [[ ''${#missing[@]} -gt 0 ]]; then
                        (
                          tmpDir="$(mktemp -d "''${TMPDIR:-/tmp}/macskk-dict.XXXXXX")" || exit 1
                          staged=""
                          cleanup() {
                            local status=$? cleanupFailed=0
                            trap - EXIT
                            if ! rm -rf -- "$tmpDir"; then
                              echo "macSKK: failed to remove temporary clone directory: $tmpDir" >&2
                              cleanupFailed=1
                            fi
                            if [[ -n "$staged" ]] && ! rm -f -- "$staged"; then
                              echo "macSKK: failed to remove staged dictionary: $staged" >&2
                              cleanupFailed=1
                            fi
                            if [[ "$status" -eq 0 && "$cleanupFailed" -ne 0 ]]; then
                              status=1
                            fi
                            exit "$status"
                          }
                          trap cleanup EXIT

                          installDict() {
                            local source="$1" target="$2"
                            [[ -f "$target" ]] && return 0

                            # Copy beside the final path, then publish without replacing a concurrent install.
                            staged="$(mktemp "$macSkkDir/.macskk-dict.XXXXXX")" || return 1
                            cp "$source" "$staged" || return 1
                            if ! ${pkgs.coreutils}/bin/ln -T -- "$staged" "$target" 2>/dev/null && [[ ! -f "$target" ]]; then
                              return 1
                            fi
                            if ! rm -f -- "$staged"; then
                              echo "macSKK: failed to remove staged dictionary: $staged" >&2
                              return 1
                            fi
                            staged=""
                          }

                          # Keep these public clones independent of user and system Git URL rewrites.
                          export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
                          ${git} -C "$tmpDir" clone --depth 1 https://github.com/skk-dev/dict skk-dev-dict || exit 1
                          ${git} -C "$tmpDir" clone --depth 1 https://github.com/uasi/skk-emoji-jisyo skk-emoji-jisyo || exit 1

                          installDict "$tmpDir/skk-dev-dict/SKK-JISYO.L" "$macSkkDir/SKK-JISYO.L" || exit 1
                          installDict "$tmpDir/skk-dev-dict/SKK-JISYO.jinmei" "$macSkkDir/SKK-JISYO.jinmei" || exit 1
                          installDict "$tmpDir/skk-dev-dict/SKK-JISYO.assoc" "$macSkkDir/SKK-JISYO.assoc" || exit 1
                          installDict "$tmpDir/skk-emoji-jisyo/SKK-JISYO.emoji.utf8" "$macSkkDir/SKK-JISYO.emoji.utf8" || exit 1
                        ) || {
                          echo "warning: macSKK: dictionary installation failed; activation continues and the next switch retries" >&2
                          exit 0
                        }
                      fi
                    ) || echo "warning: macSKK dictionary setup failed; activation continues" >&2
                  '';
              };
          };
        }
      ];
    };

  darwinConfigurations = lib.mapAttrs (
    hostname: hostConfig: mkDarwinConfiguration ({ inherit hostname; } // hostConfig)
  ) darwinHosts;

  darwinCheckConfigurations = lib.mapAttrs (
    hostname: hostConfig:
    mkDarwinConfiguration (
      {
        inherit hostname;
        username = "flake-check";
      }
      // hostConfig
    )
  ) darwinHosts;
in
{
  # darwin-rebuild switch --flake '.#macos-p' --impure
  # darwin-rebuild switch --flake '.#macos-w' --impure
  # Requires --impure because we use builtins.getEnv to read SUDO_USER
  flake.darwinConfigurations = darwinConfigurations;

  perSystem =
    { pkgs, system, ... }:
    let
      dictionaryActivation =
        darwinCheckConfigurations.macos-p.config.home-manager.users."flake-check".home.activation.setupMacSkkDict.data;
      otherDictionaryActivation =
        darwinCheckConfigurations.macos-w.config.home-manager.users."flake-check".home.activation.setupMacSkkDict.data;
      pnpmActivation =
        darwinCheckConfigurations.macos-p.config.home-manager.users."flake-check".home.activation.installPnpmPackages.data;
    in
    {
      checks = {
        macskk-dictionaries =
          assert dictionaryActivation == otherDictionaryActivation;
          pkgs.runCommand "macskk-dictionary-atomicity"
            {
              nativeBuildInputs = [
                pkgs.python3
                pkgs.bash
                pkgs.coreutils
                pkgs.git
              ];
              # The test substitutes the rendered Darwin Git/ln executables
              # with controlled native tools. Do not build Darwin binaries to
              # run this filesystem regression check on Linux.
              activation = builtins.unsafeDiscardStringContext dictionaryActivation;
              passAsFile = [ "activation" ];
            }
            ''
              python3 ${../../../scripts/nix/test-macskk-dictionaries.py} --activation "$activationPath"
              touch "$out"
            '';
        # Runs the rendered pnpm activation step under `bash -eu -o pipefail`
        # with stub tools: a missing security guard must fail activation, any
        # other pnpm failure must only warn.
        pnpm-globals-activation =
          pkgs.runCommand "pnpm-globals-activation"
            {
              nativeBuildInputs = [
                pkgs.python3
                pkgs.bash
                pkgs.coreutils
                pkgs.jq
              ];
              activation = builtins.unsafeDiscardStringContext pnpmActivation;
              passAsFile = [ "activation" ];
            }
            ''
              python3 ${../../../scripts/nix/test-pnpm-globals-activation.py} \
                --activation "$activationPath" \
                --script ${../../../scripts/nix/home-manager-pnpm-globals.sh} \
                --jq ${pkgs.jq}/bin/jq
              touch "$out"
            '';
      }
      // lib.optionalAttrs (system == "aarch64-darwin") (
        lib.mapAttrs' (
          hostname: configuration:
          lib.nameValuePair "darwinConfigurations-${hostname}-system" (
            pkgs.runCommandLocal "check-darwinConfigurations-${hostname}-system"
              {
                checkedDrvPath = builtins.unsafeDiscardStringContext configuration.system.drvPath;
              }
              ''
                printf '%s\n' "$checkedDrvPath" > "$out"
              ''
          )
        ) darwinCheckConfigurations
      );
    };
}
