# Pre-commit hooks configuration (dotfiles-specific)
# Run: nix flake check (or automatically on git commit in devShell)
{
  inputs,
  ...
}:
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      ghWorkflowFiles = "^\\.github/workflows/.*\\.(yml|yaml)$";
      rumdlConfig = pkgs.writeText "rumdl.toml" ''
        disable = ["MD041"]

        [MD013]
        code-blocks = false
        headings = false
        reflow = true
      '';
      hasBetterleaks = pkgs ? betterleaks;
      inherit (pkgs) betterleaks;
      pinactRun = pkgs.writeShellScript "pinact-run" ''
        # The Nix sandbox has no GitHub API access.
        if [ -n "''${NIX_BUILD_TOP:-}" ]; then
          set -- --fix=false --no-api "$@"
        fi
        exec ${pkgs.pinact}/bin/pinact run "$@"
      '';
      waza = "${inputs.nix-overlay.packages.${system}.waza}/bin/waza --no-update-check";
    in
    {
      packages = if hasBetterleaks then { inherit betterleaks; } else { };

      pre-commit = {
        check.enable = true;
        settings.excludes = [ "^tools/go/vendor/" ];
        settings.hooks = {
          # === General file checks ===
          end-of-file-fixer.enable = true;
          trim-trailing-whitespace = {
            enable = true;
            stages = [ "pre-commit" ];
          };
          check-added-large-files = {
            enable = true;
            stages = [ "pre-commit" ];
          };
          detect-private-keys.enable = true;
          check-merge-conflicts.enable = true;
          check-json.enable = true;
          check-yaml.enable = true;

          # === Secrets detection ===
          gitleaks = {
            enable = true;
            entry = "${pkgs.gitleaks}/bin/gitleaks protect --verbose --redact --staged";
            args = [ ];
            pass_filenames = false;
          };

          betterleaks = {
            enable = hasBetterleaks;
            entry =
              if hasBetterleaks then
                "${betterleaks}/bin/betterleaks git --pre-commit --verbose --redact --staged"
              else
                "";
            pass_filenames = false;
          };

          # === GitHub Actions linters ===
          actionlint.enable = true;

          actions-lock = {
            enable = true;
            entry = "${pkgs.writeShellScript "actions-lock-verify-local" ''
              GH_ACTIONS_LOCK_REPO_ROOT="$PWD" exec ${config.packages.gh-actions-lock}/bin/gh-actions-lock --verify-local
            ''}";
            files = "^\\.github/workflows/(.*\\.(yml|yaml)|actions\\.lock)$";
            pass_filenames = false;
          };

          ghalint = {
            enable = true;
            entry = "${pkgs.ghalint}/bin/ghalint run";
            files = ghWorkflowFiles;
          };

          pinact = {
            enable = true;
            entry = "${pinactRun}";
            files = ghWorkflowFiles;
          };

          zizmor = {
            enable = true;
            entry = "${pkgs.zizmor}/bin/zizmor";
            files = ghWorkflowFiles;
          };

          # === Nix linter ===
          statix.enable = true;
          deadnix.enable = true;
          skill-waza-check = {
            enable = true;
            entry = "${pkgs.writeShellScript "skill-waza-check" ''
              set -eu
              set -- skills/*/SKILL.md .agents/skills/*/SKILL.md
              for skill do ${waza} check "$skill"; done
              exec ${waza} tokens check --strict "$@"
            ''}";
            files = "^(skills/|\\.agents/skills/)";
            pass_filenames = false;
          };
          # Keep private paths and identifiers out of published text.
          # Let pre-commit select staged files and report only affected paths.
          private-content = {
            enable = true;
            files = ''^(skills/|\.agents/skills/|config/panepals/panepals\.md$|\.github/workflows/.*\.ya?ml$)'';
            types = [ "text" ];
            entry = "${pkgs.writeShellScript "private-content" ''
              ${pkgs.ripgrep}/bin/rg --no-config --files-with-matches --pcre2 --multiline '(?mx)
              (?: \A | ^ (?! [^\n]* private-content-scan:\s*allow-next-line ) [^\n]* \n )
              (?! [^\n]* private-content-scan:\s*allow )
              [^\n]* (?: /(?:home|Users)/[\w.-]+/ | /nix/store/[a-zA-Z0-9]{5}
                | ~/(?:ghq/|\.(?:local/state|claude|codex|dbt|config/vde))
                | 20\d{6}-\d{6}-sf[a-zA-Z0-9]+-r[a-zA-Z0-9]+-from-
                | (?:AKIA|ASIA)[A-Z0-9]{16} | arn:aws:[^:\n]+:[^:\n]*:\d{12}: | \d{12}\.dkr\.ecr\. )
              ' -- "$@" && exit 1
              # Only status 1 means no match. Propagate read or pattern failures.
              test "$?" -eq 1
            ''}";
          };
          skill-trigger-evals-check = {
            enable = true;
            entry = "${pkgs.writeShellScript "skill-trigger-evals-check" ''
              set -eu
              for skill in skills/*/SKILL.md .agents/skills/*/SKILL.md; do
                suite="''${skill%/*}/evals"
                test -s "$suite/eval.yaml"
                for task in "$suite"/tasks/*.yaml; do
                  test -s "$task"
                done
                ${waza} run "$suite/eval.yaml"
              done
            ''}";
            files = "^(skills/|\\.agents/skills/).*(SKILL\\.md|evals/.*)$";
            types = [ "file" ];
            pass_filenames = false;
            require_serial = true;
          };
          # NOTE: flake-check removed from pre-commit (too slow). Runs in CI only.

          # === Markdown linter ===
          rumdl-check = {
            enable = true;
            entry = "${pkgs.rumdl}/bin/rumdl check --config ${rumdlConfig}";
            types = [ "markdown" ];
          };
          markdown-formatter = {
            enable = true;
            entry = "${inputs.markdown-formatter.packages.${system}.prebuilt}/bin/mdfmt --write";
            types = [ "markdown" ];
          };

          # === Shell ===
          shellcheck.enable = true;

          # === Unified formatter ===
          # Skip in sandbox (treefmt-nix already runs treefmt-check separately)
          treefmt = {
            enable = true;
            entry = "${pkgs.bash}/bin/bash -c 'test -n \"$NIX_BUILD_TOP\" || ${pkgs.nix}/bin/nix fmt'";
            pass_filenames = false;
            always_run = true;
          };

          # === Language-specific linters (dotfiles) ===
          # CI runs module checks separately when Go inputs change.
          go-tools = {
            enable = true;
            entry = "${pkgs.writeShellScript "check-go-tools" ''
              set -eu
              [ -z "''${NIX_BUILD_TOP:-}" ] || exit 0
              go -C tools/go vet ./...
              go -C tools/go test -vet=off ./...
            ''}";
            files = "^tools/go/.*(\\.go|go\\.(mod|sum))$";
            pass_filenames = false;
            require_serial = true;
          };

          # Python (lint only - formatting is handled by treefmt)
          ruff-check = {
            enable = true;
            entry = "${pkgs.ruff}/bin/ruff check --fix";
            types = [ "python" ];
          };
        };
      };
    };
}
