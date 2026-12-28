# Agent skills declarative management via agent-skills-nix.
# Top-level skills/ holds global dotfiles-authored Skills; repo-local
# maintenance lives under .agents/skills/dotfiles. Generic workflows and
# review procedures come from the pinned PanePals Skill packages.
# Do not edit ~/.claude/skills or ~/.codex/skills directly.
# cf. https://github.com/Kyure-A/agent-skills-nix
{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  avoid-ai-writing-with-license = pkgs.runCommand "avoid-ai-writing-with-license" { } ''
    cp -R ${inputs.avoid-ai-writing}/skills/avoid-ai-writing "$out"
    chmod u+w "$out"
    cp ${inputs.avoid-ai-writing}/LICENSE "$out"/
  '';
  # Codex needs this upstream Skill in its implicit catalog for technical-writing.
  avoid-ai-writing-codex = pkgs.runCommand "avoid-ai-writing-codex" { } ''
    cp -R ${avoid-ai-writing-with-license} "$out"
    chmod u+w "$out/agents" "$out/agents/openai.yaml"
    substituteInPlace "$out/agents/openai.yaml" \
      --replace-fail 'allow_implicit_invocation: false' 'allow_implicit_invocation: true'
  '';

  agentLib = inputs.agent-skills.lib.agent-skills;
  skills = path: {
    inherit path;
    subdir = "skills";
  };
  panepals = lib.importJSON "${inputs.nix-overlay}/sources/panepals.json";
  activeBaseSources = {
    local.path = ../../../../skills;
    panepals = skills (
      builtins.fetchGit {
        url = "https://github.com/i9wa4/tmux-panepals.git";
        ref = "refs/tags/v${panepals.version}";
        inherit (panepals) rev;
        shallow = true;
      }
    );
    cloudflare-security-audit = skills inputs.cloudflare-security-audit-skill;
    yomiyasu = skills inputs.yomiyasu // {
      filter.nameRegex = "yomiyasu";
    };
    open-knowledge-format = skills inputs.open-knowledge-format // {
      filter.nameRegex = "okf-(consume|generate)";
    };
    avoid-ai-writing = {
      path = inputs.avoid-ai-writing;
      subdir = "skills/avoid-ai-writing";
      filter.maxDepth = 0;
    };
    gh = {
      path = pkgs.gh.src;
      subdir = "skills/gh";
      filter.maxDepth = 0;
    };
  };
  referenceOnlySources = {
    cloudflare-skills = skills inputs.cloudflare-skills;
    dbt = {
      path = inputs.dbt-agent-skills;
      subdir = "skills/dbt/skills";
    };
    azure = skills inputs.azure-skills // {
      filter.maxDepth = 1;
    };
    databricks-official = skills inputs.databricks-agent-skills;
    googleworkspace-cli = skills inputs.googleworkspace-cli;
    hashicorp-terraform = {
      path = inputs.hashicorp-agent-skills;
      subdir = "plugins/terraform/skills";
    };
    google = {
      path = inputs.google-skills;
      subdir = "skills/cloud";
    };
    aws = skills inputs.aws-agent-toolkit;
  };

  # Discover directly from source trees. Reading gh.src may realize its fixed-output derivation.
  active = agentLib.discoverCatalog activeBaseSources;
  bundle = agentLib.mkBundle {
    inherit pkgs;
    selection = active;
  };
  paths = lib.mapAttrs (
    id: skill:
    if skill.source == "open-knowledge-format" then
      pkgs.runCommand "${id}-with-license" { } ''
        cp -RL ${bundle}/${id} "$out"
        chmod u+w "$out"
        cp ${inputs.open-knowledge-format}/LICENSE.md "$out"/
      ''
    else
      "${bundle}/${id}"
  ) active;
  claude = paths // {
    avoid-ai-writing = avoid-ai-writing-with-license;
  };

  # Keep Codex opt-in when adding an active source.
  codexSources = [
    "local"
    "panepals"
    "cloudflare-security-audit"
    "avoid-ai-writing"
    "open-knowledge-format"
    "yomiyasu"
    "gh"
  ];
  codex = lib.filterAttrs (id: _: lib.elem active.${id}.source codexSources) paths // {
    avoid-ai-writing = avoid-ai-writing-codex;
  };

  references = agentLib.discoverCatalog referenceOnlySources;
  flatNames = map builtins.baseNameOf (lib.attrNames references);
in
{
  assertions = [
    {
      assertion = lib.intersectAttrs activeBaseSources referenceOnlySources == { };
      message = "Active agent skill source names are reserved.";
    }
    {
      assertion = lib.length (lib.unique flatNames) == lib.length flatNames;
      message = "Reference skill names must be unique after flattening.";
    }
  ];

  # These directories are exclusively managed. Remove manual installs after
  # preflight, before Home Manager can turn them into discoverable backups.
  home.activation.cleanSkillDirectories =
    lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
      ''
        (
          for dir in "$HOME/.claude/skills" "$HOME/.local/share/skills"; do
            [[ -L "$dir" ]] || run rm -rf -- "$dir"
          done

          dir="$HOME/.codex/skills"
          if [[ -L "$dir" || ! -d "$dir" ]]; then
            run rm -f -- "$dir"
          else
            run ${pkgs.findutils}/bin/find "$dir" -mindepth 1 -maxdepth 1 ! -name .system \
              ! -lname '/nix/store/*-home-manager-files/*' -exec rm -rf -- {} +
          fi
        )
      '';

  home.file =
    lib.mapAttrs
      (_: source: {
        inherit source;
        force = true;
      })
      (
        {
          ".claude/skills" = pkgs.linkFarm "claude-skills" claude;
          ".local/share/skills" = agentLib.mkBundle {
            inherit pkgs;
            name = "agent-skills-reference-only-bundle";
            selection = lib.mapAttrs (id: skill: skill // { id = builtins.baseNameOf id; }) references;
          };
        }
        // lib.mapAttrs' (id: source: lib.nameValuePair ".codex/skills/${id}" source) codex
      );
}
