# Zsh configuration (managed by home-manager programs.zsh)
# Replaces config/zsh/.zshenv, .zshrc
# Modular source files remain in config/zsh/
{
  pkgs,
  lib,
  config,
  dotfilesDir,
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
      # System
      ''
        export EDITOR=nvim
        export VISUAL=nvim
        export TZ="Asia/Tokyo"
      ''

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

            # A long-lived tmux server may pass an old Home Manager CA path
            # even after activation has switched to nix-darwin's stable bundle.
            # Migrate only the former dotfiles-managed CA pair; preserve custom
            # trust settings and per-command overrides that name a bundle.
            # Like the branch below, the migration never fires when
            # NIX_SSL_CERT_FILE names a custom bundle: it must be unset,
            # the managed bundle or the old no-trust-rules bundle.
            # Also repair the state "SSL_CERT_DIR is the managed empty
            # directory and SSL_CERT_FILE is unset or empty", which trusts no
            # CA (curl and gh fail TLS verification). An explicit
            # `env -u SSL_CERT_FILE zsh` lands in this same state and is
            # repaired too. That branch never fires when NIX_SSL_CERT_FILE
            # names a custom bundle. Values come from home.sessionVariables
            # so they cannot drift from the managed pair.
            if [[ ( "''${SSL_CERT_DIR-}" == /nix/store/*-empty-directory \
              && ( -z "''${SSL_CERT_FILE-}" \
                || "''${SSL_CERT_FILE-}" == /nix/store/*-nss-cacert-*/etc/ssl/certs/ca-no-trust-rules-bundle.crt ) \
              && ( -z "''${NIX_SSL_CERT_FILE-}" \
                || "''${NIX_SSL_CERT_FILE-}" == '${sessionVars.SSL_CERT_FILE}' \
                || "''${NIX_SSL_CERT_FILE-}" == /nix/store/*-nss-cacert-*/etc/ssl/certs/ca-no-trust-rules-bundle.crt ) ) \
              || ( ( "''${SSL_CERT_DIR-}" == '${sessionVars.SSL_CERT_DIR}' \
                  || "''${SSL_CERT_DIR-}" == '${sessionVars.SSL_CERT_DIR}/' ) \
                && -z "''${SSL_CERT_FILE-}" \
                && ( -z "''${NIX_SSL_CERT_FILE-}" \
                  || "''${NIX_SSL_CERT_FILE-}" == '${sessionVars.SSL_CERT_FILE}' \
                  || "''${NIX_SSL_CERT_FILE-}" == /nix/store/*-nss-cacert-*/etc/ssl/certs/ca-no-trust-rules-bundle.crt ) ) ]]; then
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

      # Application Settings
      ''
        # Claude
        export CLAUDE_CONFIG_DIR="''${HOME}"/.claude

        # Codex
        export CODEX_HOME="''${HOME}"/.codex

        # fzf
        export FZF_DEFAULT_OPTS="--reverse --bind 'ctrl-y:accept'"

        # Neovim
        export NVIM_APPNAME=nvim

        # Nix
        export NIXPKGS_ALLOW_UNFREE=1

        # Python
        export PIP_REQUIRE_VIRTUALENV=1
      ''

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
      export SHELL="$(command -v zsh)"

      # Disable Ctrl-D to exit
      setopt IGNORE_EOF
      # Disable Ctrl-S/Ctrl-Q flow control (frees Ctrl-S for other keybinds)
      setopt NO_FLOW_CONTROL
      # Allow comments in interactive shell (useful for pasting commands with #)
      setopt INTERACTIVE_COMMENTS

      # tirith (interactive-shell command guard; human terminal sessions only -
      # AI-agent Bash-tool invocations spawn non-interactive zsh and never
      # source this file, see bash-commands-denied.nix for that path instead)
      # eval "$(tirith init --shell zsh)"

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
      source "${zshDir}/zoxide.zsh"

      # Safe-chain
      if [[ -f ~/.safe-chain/scripts/init-posix.sh ]]; then
        source ~/.safe-chain/scripts/init-posix.sh
        # Keep npm/npx absent while retaining Safe-chain wrappers for pnpm, uv, etc.
        unfunction npm npx 2>/dev/null || true
      fi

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
