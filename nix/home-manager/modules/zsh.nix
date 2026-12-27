{
  pkgs,
  config,
  dotfilesDir,
  overlayPackages,
  ...
}:
let
  zshDir = "${dotfilesDir}/config/zsh";
  sessionVars = config.home.sessionVariables;
in
{
  programs.zsh = {
    enable = true;
    dotDir = "${config.xdg.configHome}/zsh";
    # config/zsh/completion.zsh owns compinit.
    completionInit = "";
    envExtra = ''source "${zshDir}/zshenv"'';
    initContent = ''
      # Prefer the pinned binary over old pnpm shims.
      safe-chain() { ${overlayPackages.safe-chain}/bin/safe-chain "$@"; }
      source "${zshDir}/zshrc"
    '';
  };

  xdg.configFile."zsh/nix.zsh".text =
    if pkgs.stdenv.hostPlatform.isDarwin then
      ''
        # Nix PATH recovery (in case macOS update overwrites /etc/zshenv)
        if [ -z "''${__NIX_DARWIN_SET_ENVIRONMENT_DONE-}" ]; then
          if [ -e '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh' ]; then
            . '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh'
          fi
        fi

        # Repair only stale tmux CA paths or an empty managed directory.
        # Preserve custom trust settings, including NIX_SSL_CERT_FILE.
        if [[ (-z "''${NIX_SSL_CERT_FILE-}" ||
          "''${NIX_SSL_CERT_FILE-}" == '${sessionVars.SSL_CERT_FILE}' ||
          "''${NIX_SSL_CERT_FILE-}" == /nix/store/*-nss-cacert-*/etc/ssl/certs/ca-no-trust-rules-bundle.crt) &&
          (("''${SSL_CERT_DIR-}" == /nix/store/*-empty-directory &&
          (-z "''${SSL_CERT_FILE-}" ||
          "''${SSL_CERT_FILE-}" == /nix/store/*-nss-cacert-*/etc/ssl/certs/ca-no-trust-rules-bundle.crt)) ||
          (("''${SSL_CERT_DIR-}" == '${sessionVars.SSL_CERT_DIR}' || "''${SSL_CERT_DIR-}" == '${sessionVars.SSL_CERT_DIR}/') && -z "''${SSL_CERT_FILE-}")) ]]; then
          if [[ "''${NIX_SSL_CERT_FILE-}" == /nix/store/*-nss-cacert-*/etc/ssl/certs/ca-no-trust-rules-bundle.crt ]]; then
            export NIX_SSL_CERT_FILE='${sessionVars.SSL_CERT_FILE}'
          fi
          export SSL_CERT_FILE='${sessionVars.SSL_CERT_FILE}'
          export SSL_CERT_DIR='${sessionVars.SSL_CERT_DIR}'
        fi
      ''
    else
      ''
        # Home-manager session variables (standalone HM without nix-darwin)
        if [ -f "/etc/profiles/per-user/''${USER}/etc/profile.d/hm-session-vars.sh" ]; then
          source "/etc/profiles/per-user/''${USER}/etc/profile.d/hm-session-vars.sh"
        fi
      '';
}
