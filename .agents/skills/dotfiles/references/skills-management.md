# Skills Management

Manage the authored global Skills in `skills/` and the repository-local
maintenance Skill in `.agents/skills/dotfiles/`. The Claude pointer at
`.claude/skills/dotfiles` resolves to the latter. Keep runtime hooks and
engine configuration in their Nix sources.

**USE FOR:** add, edit, rename, remove, inspect, validate, or publish Agent
Skills; improve frontmatter, trigger descriptions, body structure, references,
scripts, assets, or eval files; run Waza, packaging dry runs,
pre-commit/CI harnesses, and catalog diagnostics.

**DO NOT USE FOR:** runtime hooks, engine config, broad docs migrations, or
generated outputs:
`~/.claude/skills` (private-content-scan: allow; generic output)
and `~/.codex/skills` (private-content-scan: allow; generic output).

## 1. Workflow

1. Inspect the applicable Skill root, validation harnesses, the target Skill,
   and `git status`.
2. Edit only requested skill sources and necessary pointers. Keep `SKILL.md`
   short; move optional detail to references.
3. Keep the Skill's offline trigger eval under its own `evals/` in sync:
   update `tasks/*.yaml` prompts when USE FOR / DO NOT USE FOR triggers
   change. For a new skill, scaffold with
   `waza new eval <name> --output skills/<name>/evals/eval.yaml`, set
   `executor: mock`, and use `trigger` graders (deterministic, no model).
4. Check the target before and after edits. Substitute the Skill directory
   for `skills/example` in the commands below.
5. Report remaining findings. Follow [Releasing](../../../../RELEASING.md)
   for tag checks and GitHub Release creation.

## 2. Troubleshooting

```sh
waza --no-update-check check skills/example/SKILL.md --format json
waza --no-update-check tokens check --strict skills/example/SKILL.md
waza --no-update-check run skills/example/evals/eval.yaml
git diff --check
```

Inspect each entry in `.skills[]`. A successful check can still report
`.ready=false`. Review frontmatter, directory names, broken links, trigger
wording and token budgets. Move optional material to references. Include
Japanese prompts when they reflect actual use.

## 3. Validation Stages

- Changes under `skills/` or `.agents/skills/` trigger the pinned Waza from
  nix-overlay for both trees. Pre-commit and `nix flake check` use the same
  hooks. Command failures, strict token limits and failed offline evaluations
  block the check. Readiness and link findings can be advisory.
- Pre-commit's built-in `pygrep` checks release text for local paths,
  runtime IDs and cloud identifiers. It honors inline and next-line
  exceptions. GitLeaks and Betterleaks still scan for secrets. The old
  custom staged-file discovery and report mode are gone.
- CI runs `gh skill publish --dry-run` to check packaging. Home Manager
  consumes the local Skill tree directly. Neither step enforces the former
  custom check for a second frontmatter block later in a document.
  The 138-character description advisory and custom JSON readiness
  gate have also been retired.

## 4. Eval Suites

Every retained Skill has a deterministic trigger-accuracy eval at
`<skill-root>/<skill>/evals/eval.yaml` (mock executor, offline `trigger`
graders): positives are curated realistic prompts, negatives come from a
far-domain skill's prompt. The pre-commit hook runs the pinned Waza once per
Skill in both roots. A missing suite or empty task directory fails the check.
The same hook runs in `nix flake check`. For a failed prompt, check whether
the description still matches the intended task.

Deliberately deferred (needs a real model):

- `waza run --model ...` via the embedded Copilot CLI consumes Copilot
  premium requests; useful locally for behavioral evals, not wired into CI.
- `waza gate` regression gating becomes useful once stochastic real-model
  results exist; offline trigger runs are deterministic, so plain pass/fail
  is equivalent.
- `waza spec verify skills/<name> skills/<name>/evals/eval.yaml` reports
  which USE FOR phrases lack eval coverage; grow tasks toward full coverage.
- `waza adversarial --skill <name>` prompt-injection/scope packs need a live
  engine for real signal (`--engine mock` is plumbing smoke only).

When adding or renaming a skill, update its eval suite in the same change;
the suite is the enforced record of the skill's trigger surface.
