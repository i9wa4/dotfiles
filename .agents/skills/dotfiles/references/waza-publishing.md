# Waza and Publishing

## 1. Validation Layers

Keep Waza, prompt evals, quality checks, and GitHub CLI packaging checks as
separate evidence layers:

| Layer                        | Use For                                     | Default Gate |
| ---------------------------- | ------------------------------------------- | ------------ |
| `waza check`                 | Structural readiness and eval schema checks | Yes          |
| `waza run evals/...`         | Prompt cases and skill-routing behavior     | No           |
| `waza quality`               | LLM-judged skill clarity and anti-patterns  | No           |
| `gh skill publish --dry-run` | GitHub CLI packaging and publish validation | Release flow |

Do not treat `waza check` as the trigger-quality or eval-success gate. It
loads `SKILL.md`, checks compliance, token budget, links, spec checks, and eval
or task schemas when present. Eval absence can still coexist with
`.skills[].ready == true`, so use eval coverage as advisory evidence unless a
task explicitly adds a release or regression gate for it.

Use prompt cases when changing trigger descriptions, compatibility triggers, or
adjacent skills. Include Japanese prompt cases when real requests are Japanese.
A Waza trigger test is not static lint: `waza run` executes prompt cases
through the configured executor and compares recorded skill invocations. With
the normal `copilot-sdk` executor, local runs need Copilot auth, and CI runs
need token-based auth. `executor: mock` is local simulation and does not prove
real routing behavior.

Treat `waza quality` as optional, model-backed review. It is useful for
clarity, completeness, trigger precision, scope coverage, and anti-pattern
feedback, but it is not suitable for default pre-commit unless the invocation
is deterministic, non-interactive, credential-free, and scoped.

## 2. Waza Loop

Use Waza for every skill-source change when available.

Baseline a target skill before editing:

```sh
waza --no-update-check check skills/<name> --format json
```

Inspect readiness fields explicitly:

```sh
waza --no-update-check check skills/<name> --format json |
  jq -r '
    .skills[] |
    [
      .name,
      .ready,
      .compliance.level,
      .tokenBudget.status,
      (.evaluation != null)
    ] |
    @tsv
  '
```

`waza check` reports readiness findings and can exit 0 even when a Skill
is not ready. Review spec and link findings directly. The hook no longer
interprets the JSON report or blocks on broken links. The Nix sandbox has
no network access. The separate `waza tokens check --strict` command fails
on token limit violations.

Prioritize Waza findings in this order:

1. Invalid spec/frontmatter, mismatched name or directory, and broken links.
2. Trigger clarity in `description`, including enough detail for discovery.
3. Token budget, usually by moving optional detail into `references/`.
4. Missing eval coverage when the skill encodes behavior worth regression
   testing.
5. Advisory complexity or structure findings when they do not expand the task.

## 3. GitHub CLI Release Validation

Use `gh skill publish --dry-run` for release-flow publishability. In the GitHub
CLI versions used here, validate-only behavior is exposed through
`publish --dry-run`; there is no separate `gh skill validate` subcommand.
CI checks Skill packaging without publishing. For the release workflow and
its pinned CLI command, see [Releasing](../../../../RELEASING.md).

## 4. Dotfiles Checks

For source-only skill edits:

```sh
bash scripts/validation/validate-skill-frontmatter.sh skills
waza --no-update-check check skills/<name>/SKILL.md
waza --no-update-check tokens check --strict skills/<name>/SKILL.md
git diff --check
```

The `skill-waza-check` hook checks all Skill entry points under `skills/`
and `.agents/skills/` when either tree changes. Local commits and
`nix flake check` use the same Waza package from nix-overlay.

Run relevant pre-commit hooks for changed skill/docs files. Run `nix flake
check` when Nix, workflow, or shared harness files changed. `nix run '.#switch'`
is only needed when verifying installed runtime output.

Pre-commit also runs frontmatter checks, private-content scanning, offline
trigger tests and formatting. Keep live model evaluation separate.
