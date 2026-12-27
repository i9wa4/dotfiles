---
name: external-references
license: MIT
metadata:
  version: "1.0.0"
description: |
  USE FOR: Consulting installed reference Skills for Cloudflare, dbt,
  Azure, Databricks, AWS, Terraform or Google Workspace,
  and assessing requested activation.
  DO NOT USE FOR: General web searches, installation/configuration
  changes or Cloudflare security audits.
---

# External references

Read dormant reference-only packs directly. For Cloudflare security audits use
the active `security-audit` Skill.

1. List `~/.local/share/skills/` if the directory name is unclear.
   Open the matching guide, for example
   `~/.local/share/skills/terraform-style-guide/SKILL.md`.
2. To verify a provider pack, check `referenceOnlySources` in
   `nix/home-manager/agents/shared/agent-skills.nix`. The groups are
   `cloudflare-skills`, `dbt`, `azure`, `databricks-official`, `google`,
   `aws`, `googleworkspace-cli` and `hashicorp-terraform`.
3. Only on an explicit request to make a pack invokable, assess how to promote
   it with the dotfiles maintainer. Claude uses `activeBaseSources` and
   `i9wa4.agentSkills.extraSources`. Wrapper sources are Claude-only. Codex
   needs an active base source listed in `codexSources`.
