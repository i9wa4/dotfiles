{
  pkgs,
  inputs,
  lib,
  config,
  username,
  ...
}:
let
  # Platform-agnostic paths
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
  homeDir = if isDarwin then "/Users/${username}" else "/home/${username}";
  ghqRoot = "${homeDir}/ghq"; # cf. git config --global ghq.root
  dotfilesDir = "${ghqRoot}/github.com/i9wa4/dotfiles";

  # Direct symlink (not via Nix store) - changes reflect immediately
  symlink = config.lib.file.mkOutOfStoreSymlink;
  system = pkgs.stdenv.hostPlatform.system;

  # Use nix-darwin's filtered CA bundle through its stable /etc path on macOS.
  # Node normally uses bundled roots, so opt it into OpenSSL's CA settings.
  clientNode = pkgs.writeShellScript "node" ''
    exec ${pkgs.nodejs_24}/bin/node --use-openssl-ca "$@"
  '';

  # AI agent CLIs from llm-agents.nix flake input
  # (uses upstream nixpkgs pin to match cache.numtide.com binaries)
  llmAgents = inputs.llm-agents.packages.${system};
  backlogMd = inputs.backlog-md.packages.${system}.default;
  markdownFormatter = inputs.markdown-formatter.packages.${system}.default;
  panepalsPackage = inputs.panepals.packages.${system}.default;
  overlayPackages = inputs.nix-overlay.packages.${system};

in
{
  _module.args = {
    inherit
      dotfilesDir
      ghqRoot
      homeDir
      overlayPackages
      ;
  };

  imports = [
    # programs.*
    ./modules/bash.nix
    ./modules/git.nix
    ./modules/gh.nix
    ./modules/lazygit.nix
    ./modules/zsh.nix
    # xdg.configFile
    ./modules/editorconfig.nix
    # home.activation
    # AI agent tools
    ./agents
  ];
  # Use ~/.config/ instead of ~/Library/Application Support/ on macOS
  xdg.enable = true;

  home = {
    # User info (username is passed from flake.nix via extraSpecialArgs)
    inherit username;
    homeDirectory = lib.mkForce homeDir;
    enableNixpkgsReleaseCheck = false;

    # Home Manager state version
    # Set to the version of home-manager at initial installation. Do not change.
    # NOTE: This is NOT the home-manager release version. It controls internal
    # migration behavior. Bumping it can trigger unexpected state changes.
    # cf. https://nix-community.github.io/home-manager/options.xhtml#opt-home.stateVersion
    stateVersion = "25.11";

    # PATH additions (prepended to $PATH)
    # cf. https://nix-community.github.io/home-manager/options.xhtml#opt-home.sessionPath
    sessionPath = [
      # Prefer Nix over leftover global npm shims on existing machines.
      "${overlayPackages.cf}/bin"
      "${overlayPackages.vde-layout}/bin"
      "${overlayPackages.vde-monitor}/bin"
      "${homeDir}/.local/bin"
      "${dotfilesDir}/scripts/bin"
    ];

    # nix-darwin already blacklists compromised eMudhra trust paths in its
    # system CA bundle and sets NIX_SSL_CERT_FILE to this stable location.
    # Route file-based consumers through the same bundle without storing a
    # generation-specific path in the session environment. Keep the CA
    # directory empty to avoid merging other OpenSSL trust directories.
    sessionVariables = lib.optionalAttrs isDarwin {
      SSL_CERT_FILE = "/etc/ssl/certs/ca-certificates.crt";
      SSL_CERT_DIR = "/var/empty";
    };

    # User packages (managed by home-manager)
    # For project-specific tools, use devShell or mise instead
    packages = [
      # System
      pkgs.gnumake
      # nixpkgs
      (pkgs.python3.withPackages (ps: [ ps.pynvim ]))
      pkgs.acli
      pkgs.awscli2
      pkgs.azure-cli
      pkgs.fd
      pkgs.fzf
      pkgs.ghq
      pkgs.go
      pkgs.google-cloud-sdk
      pkgs.gws
      pkgs.harper
      pkgs.jq
      pkgs.neovim
      # Restore pkgs.nixd once nixpkgs handles LLVM's VFS argument.
      (pkgs.nixd.overrideAttrs (old: {
        postPatch =
          (old.postPatch or "")
          + lib.optionalString (old.version == "2.9.4") ''
            sed -i '/ParseCommandLineOptions(.*", nullptr,$/s/nullptr,$/nullptr, nullptr,/' \
              tools/nixd.cpp tools/nixd-attrset-eval.cpp
          '';
      }))
      pkgs.ripgrep
      pkgs.rumdl
      pkgs.shellcheck
      pkgs.tmux
      pkgs.uv
      pkgs.vale
      pkgs.vim
      pkgs.zoxide
      # Other Tools
      backlogMd
      markdownFormatter
      (pkgs.callPackage ../packages/go-tools.nix { })
      panepalsPackage
      # Keep private node_modules out of the shared profile.
      (pkgs.buildEnv {
        name = "npm-clis";
        paths = [
          overlayPackages.cf
          overlayPackages.vde-layout
          overlayPackages.vde-monitor
        ];
        pathsToLink = [ "/bin" ];
      })
      overlayPackages.databricks-cli
      overlayPackages.safe-chain
      overlayPackages.waza
      # AI agent CLIs (versions tracked by flake.lock; was previously installed via nix profile)
      # ccusage includes Codex usage subcommands.
      # Antigravity exposes the `agy` command.
      llmAgents.antigravity-cli
      llmAgents.ccusage
      llmAgents.claude-code
      llmAgents.codex
    ]
    ++ lib.optionals isDarwin [
      # Prefer Nix curl; both it and Apple curl honor the stable filtered
      # SSL_CERT_FILE set above when launched from the user session.
      pkgs.curl
    ]
    ++ lib.optionals (!isDarwin) [
      pkgs.mise
      pkgs.podman
      pkgs.podman-compose
    ];

    # ==========================================================================
    # Dotfiles (direct symlink via mkOutOfStoreSymlink)
    # Changes reflect immediately without rebuild
    # cf. Makefile MF_LINK_HOME_ROWS and MF_LINK_XDG_ROWS
    # ==========================================================================
    file = {
      ".vale.ini".source = symlink "${dotfilesDir}/config/vale/.vale.ini";
      # Expose only node, without npm or npx.
      ".local/bin/node".source = if isDarwin then clientNode else "${pkgs.nodejs_24}/bin/node";
    };
  };

  home.activation.setupEnvrc = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    [[ -f "${dotfilesDir}/.envrc" ]] || echo 'use flake' | tee "${dotfilesDir}/.envrc" >/dev/null
  '';

  xdg.configFile = {
    "tmux-plugins.conf".text = "run-shell ${inputs.tmux-resurrect}/resurrect.tmux\n";
    # symlink
    "kitty".source = symlink "${dotfilesDir}/config/kitty";
    "nvim".source = symlink "${dotfilesDir}/config/nvim/nvim";
    # These source links change as soon as the primary checkout changes; see
    # panepals-cutover.md before merging the renamed tmux/VDE configuration.
    "tmux".source = symlink "${dotfilesDir}/config/tmux";
    # PanePals supplies the standard team; custom panepals.md is an explicit user override.
    "vde".source = symlink "${dotfilesDir}/config/vde";
    "vim".source = symlink "${dotfilesDir}/config/vim";
    # Nix store
    # "kitty".source = ../../config/kitty;
  };

  # Nix settings (user-level, written to ~/.config/nix/nix.conf)
  # nix.package is required by HM when writing nix.conf
  # mkDefault allows nix-darwin integration to forward its own nix.package without conflict
  nix.package = lib.mkDefault pkgs.nix;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  programs = {
    # Let Home Manager manage itself
    home-manager.enable = true;

    # nix-index-database: comma (run uninstalled commands via nix-index)
    nix-index-database.comma.enable = true;

    # nh: unified Nix helper. On Linux/WSL, run a weekly user-profile cleanup
    # with a conservative retention window. Darwin keeps the existing
    # nix-darwin system GC; Home Manager's nh launchd wrapper passes
    # extraArgs as one argument, so avoid enabling scheduled clean there.
    nh = {
      enable = true;
      clean = {
        enable = !isDarwin;
        dates = "weekly";
        extraArgs = "--keep-since 30d --keep-one";
      };
    };

    # direnv (auto-activate devShell when cd into project)
    # Note: zsh hook is loaded manually in modules/zsh.nix.
    direnv = {
      enable = true;
      nix-direnv.enable = true;
      enableZshIntegration = false; # Handled manually in modules/zsh.nix
    };
  };
}
