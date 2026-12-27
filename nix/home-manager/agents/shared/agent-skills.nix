# Agent skills declarative management via agent-skills-nix.
# Top-level skills/ holds global dotfiles-authored Skills; repo-local
# maintenance lives under .agents/skills/dotfiles. Generic workflows and
# review procedures come from the pinned PanePals Skill packages.
# Do not edit ~/.claude/skills or ~/.codex/skills directly.
# cf. https://github.com/Kyure-A/agent-skills-nix
{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.i9wa4.agentSkills;
  sourceType = lib.types.submodule (_: {
    options = {
      input = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Flake input name providing this source.";
      };

      path = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Local path fallback instead of `input`.";
      };

      subdir = lib.mkOption {
        type = lib.types.str;
        default = ".";
        description = "Subdirectory under the input/path that contains skills.";
      };

      idPrefix = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional prefix to prepend to discovered skill IDs.";
      };

      filter = {
        maxDepth = lib.mkOption {
          type = lib.types.nullOr lib.types.ints.positive;
          default = null;
          description = "Maximum recursion depth when discovering SKILL.md directories.";
        };

        nameRegex = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Optional regex to restrict discovered skill paths.";
        };
      };
    };
  });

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
  activeBaseSources = {
    local.path = ../../../../skills;
    panepals = skills inputs.panepals;
    cloudflare-security-audit = skills inputs.cloudflare-security-audit-skill;
    yomiyasu = skills inputs.yomiyasu // {
      filter.nameRegex = "yomiyasu";
    };
    avoid-ai-writing = {
      path = inputs.avoid-ai-writing;
      subdir = "skills/avoid-ai-writing";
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

  # Discover from source paths so evaluating file names never builds a derivation.
  active = agentLib.discoverCatalog (activeBaseSources // cfg.extraSources);
  bundle = agentLib.mkBundle {
    inherit pkgs;
    selection = active;
  };
  paths = lib.mapAttrs (id: _: "${bundle}/${id}") active;
  claude = paths // {
    avoid-ai-writing = avoid-ai-writing-with-license;
  };

  # Wrapper sources are Claude-only, even when promoting a reference pack.
  codexSources = [
    "local"
    "panepals"
    "cloudflare-security-audit"
    "avoid-ai-writing"
    "yomiyasu"
  ];
  codex = lib.filterAttrs (id: _: lib.elem active.${id}.source codexSources) paths // {
    avoid-ai-writing = avoid-ai-writing-codex;
  };

  references = agentLib.discoverCatalog referenceOnlySources;
  flatNames = map builtins.baseNameOf (lib.attrNames references);
in
{
  options.i9wa4.agentSkills.extraSources = lib.mkOption {
    type = lib.types.attrsOf sourceType;
    default = { };
    description = ''
      Additional agent-skills-nix sources injected by wrapper flakes.
      Public dotfiles keeps this empty; private wrappers may add private
      sources without adding private inputs to this public flake.
    '';
  };

  config = {
    assertions = [
      {
        assertion = lib.intersectAttrs activeBaseSources (referenceOnlySources // cfg.extraSources) == { };
        message = "Active agent skill source names are reserved.";
      }
      {
        assertion = lib.length (lib.unique flatNames) == lib.length flatNames;
        message = "Reference skill names must be unique after flattening.";
      }
    ];

    home.file = {
      ".claude/skills".source = pkgs.linkFarm "claude-skills" claude;
      ".local/share/skills".source = agentLib.mkBundle {
        inherit pkgs;
        name = "agent-skills-reference-only-bundle";
        selection = lib.mapAttrs (id: skill: skill // { id = builtins.baseNameOf id; }) references;
      };
    }
    # Codex creates .system at runtime, so keep the parent directory writable.
    // lib.mapAttrs' (id: source: lib.nameValuePair ".codex/skills/${id}" { inherit source; }) codex;
  };
}
