# AGENTS.md

Follow @CONTRIBUTING.md for setup and checks. Read the
[dotfiles Skill](.agents/skills/dotfiles/SKILL.md) for machine-specific
procedures. Keep those procedures in the Skill references. Agents may run
`nix run '.#switch'` for user changes after setup. Leave system activation
to the user.

Do not preserve backward compatibility unless the user explicitly requests
it. Remove obsolete interfaces and their workarounds in the same change.
See the
[design policy](.agents/skills/dotfiles/references/agent-configuration.md#1-source-ownership).

Follow @RELEASING.md only when the user explicitly requests a release.
