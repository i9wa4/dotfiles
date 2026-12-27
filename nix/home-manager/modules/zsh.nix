# Zsh configuration (managed by home-manager programs.zsh)
# Replaces config/zsh/.zshenv, .zshrc
# Modular source files remain in config/zsh/
{
  pkgs,
  lib,
  config,
  dotfilesDir,
  overlayPackages,
  ...
}:
let
  zshDir = "${dotfilesDir}/config/zsh";
  # Only evaluated on Darwin, where default.nix defines SSL_CERT_FILE/DIR.
  sessionVars = config.home.sessionVariables;
in
{
  programs.zsh = {
    enable = true;
    dotDir = "${config.xdg.configHome}/zsh";
    # compinit is owned by config/zsh/completion.zsh to avoid double initialization.
    completionInit = "";

    # ========================================================================
    # .zshenv (envExtra)
    # ========================================================================
    envExtra = lib.concatStringsSep "\n" [
      (config.lib.zsh.exportAll {
        EDITOR = "nvim";
        VISUAL = "nvim";
        TZ = "Asia/Tokyo";
      } { })

      # locale
      ''
        if locale -a 2>/dev/null | grep -q "en_US.UTF-8"; then
          export LC_ALL=en_US.UTF-8
        else
          export LC_ALL=C.UTF-8
        fi
      ''

      # Platform-specific PATH recovery
      (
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
          ''
      )

      # PATH deduplication (prevents duplicates in nested shells, e.g. tmux)
      ''
        typeset -U path PATH
      ''

      # Platform-specific PATH additions
      ''
        # Linux snap
        if [[ -d /snap/bin ]]; then
          export PATH="''${PATH}":/snap/bin
        fi

        # macOS Homebrew
        if [[ -d /opt/homebrew ]]; then
          export PATH=/opt/homebrew/bin:"''${PATH}"
        fi
      ''

      (config.lib.zsh.exportAll {
        CLAUDE_CONFIG_DIR = "$HOME/.claude";
        CODEX_HOME = "$HOME/.codex";
        FZF_DEFAULT_OPTS = "--reverse --bind 'ctrl-y:accept'";
        NVIM_APPNAME = "nvim";
        NIXPKGS_ALLOW_UNFREE = 1;
        PIP_REQUIRE_VIRTUALENV = 1;
      } { })

      # Local config (machine-specific, not version controlled)
      ''
        if [[ -f ~/.zshenv.local ]]; then
          source ~/.zshenv.local
        fi
      ''
    ];

    # ========================================================================
    # .zshrc (initContent)
    # ========================================================================
    initContent = ''
      SHELL="$(command -v zsh)"
      export SHELL

      setopt IGNORE_EOF NO_FLOW_CONTROL INTERACTIVE_COMMENTS

      # direnv (immediate loading - needs to run before first prompt for .envrc)
      eval "$(direnv hook zsh)"

      # mise
      eval "$(mise activate zsh)"

      # Source modular configs
      source "${zshDir}/aws.zsh"
      source "${zshDir}/completion.zsh"
      source "${zshDir}/history-fzf.zsh"
      source "${zshDir}/keybind.zsh"
      source "${zshDir}/prompt.zsh"
      source "${zshDir}/snippet.zsh"
      source "${zshDir}/tmux-session.zsh"
      source "${zshDir}/navigation.zsh"

      # Use the pinned binary even if an old pnpm shim is still on PATH.
      safe-chain() { ${overlayPackages.safe-chain}/bin/safe-chain "$@"; }
      for tool in uv uvx pip pip3 pipx poetry pdm python python3; do
        alias "$tool=safe-chain $tool"
      done
      unset tool

      # Local config (machine-specific, not version controlled)
      if [[ -f ~/.zshrc.local ]]; then
        source ~/.zshrc.local
      fi
    '';

    # ========================================================================
    # History
    # ========================================================================
    history = {
      append = true;
      extended = true;
      expireDuplicatesFirst = true;
      ignoreAllDups = true;
      ignoreDups = true;
      ignoreSpace = true;
      path = "$HOME/.zsh_history";
      save = 1000000;
      share = true;
      size = 1000000;
    };
  };
}
