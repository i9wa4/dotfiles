{
  description = "i9wa4 dotfiles";

  nixConfig = {
    extra-substituters = [
      "https://nix-community.cachix.org"
      "https://cache.numtide.com"
    ];
    extra-trusted-public-keys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];
  };

  inputs = {
    # No follows
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";

    # Follows nixpkgs
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-index-database = {
      url = "github:Mic92/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    markdown-formatter = {
      url = "github:i9wa4/markdown-formatter";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        flake-parts.follows = "flake-parts";
        git-hooks.follows = "git-hooks";
        treefmt-nix.follows = "treefmt-nix";
      };
    };
    # Follows nixpkgs
    agent-skills = {
      url = "github:Kyure-A/agent-skills-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # No follows (use upstream nixpkgs pin to match cache.numtide.com binaries)
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };

    panepals = {
      url = "github:i9wa4/tmux-panepals/v0.24.0";
    };
    nix-overlay = {
      url = "github:i9wa4/nix-overlay";
      inputs.git-hooks.follows = "git-hooks";
    };

    # Pinned to a commit; no follows (keeps upstream's nixpkgs/bun2nix pin)
    backlog-md = {
      url = "github:MrLesk/Backlog.md/3f6349bae5c26abdf5ac528c3a9fdde723a9ab6c";
    };

    # Non-flake sources
    tmux-resurrect = {
      url = "github:tmux-plugins/tmux-resurrect";
      flake = false;
    };
    avoid-ai-writing = {
      url = "github:conorbronsdon/avoid-ai-writing";
      flake = false;
    };
    yomiyasu = {
      url = "github:nanaism/yomiyasu";
      flake = false;
    };
    azure-skills = {
      url = "github:microsoft/azure-skills";
      flake = false;
    };
    cloudflare-security-audit-skill = {
      url = "github:cloudflare/security-audit-skill";
      flake = false;
    };
    cloudflare-skills = {
      url = "github:cloudflare/skills";
      flake = false;
    };
    dbt-agent-skills = {
      url = "github:dbt-labs/dbt-agent-skills";
      flake = false;
    };
    databricks-agent-skills = {
      url = "github:databricks/databricks-agent-skills";
      flake = false;
    };
    hashicorp-agent-skills = {
      url = "github:hashicorp/agent-skills";
      flake = false;
    };
    google-skills = {
      url = "github:google/skills";
      flake = false;
    };
    aws-agent-toolkit = {
      url = "github:aws/agent-toolkit-for-aws";
      flake = false;
    };
    googleworkspace-cli = {
      url = "github:googleworkspace/cli";
      flake = false;
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      # Supported systems (x86_64-darwin excluded - Apple Silicon only)
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];

      imports = [ ./nix/flake-parts ];

      # Per-system outputs (devShells, etc.)
      perSystem =
        {
          config,
          pkgs,
          ...
        }:
        {
          # nix develop
          devShells = {
            # Local development (includes CI tools + pre-commit hooks)
            default = pkgs.mkShell {
              packages = [ config.packages.reco ];
              shellHook = ''
                ${config.pre-commit.installationScript}
                # git then uses its default hooks folder, which linked worktrees share
                git config --local --unset-all core.hooksPath || true
              '';
            };
            # CI environment (no pre-commit hooks needed; gitleaks for history
            # scan, gh for the skill spec-conformance check)
            ci = pkgs.mkShell {
              packages = [
                pkgs.gh
                pkgs.go
                pkgs.golangci-lint
                pkgs.govulncheck
                pkgs.gitleaks
              ]
              ++ pkgs.lib.optionals (config.packages ? betterleaks) [
                config.packages.betterleaks
              ];
            };
          };
        };
    };
}
