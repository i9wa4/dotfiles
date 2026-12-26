# Releasing

## 1. Check the release

After the reviewed changes land on `main`, start with a clean working tree.

```sh
git switch main
git pull --ff-only origin main
git status --short --branch
git log -1 --oneline
```

Continue only if HEAD is the reviewed commit on origin/main, CI passed,
and there are no local changes.

Confirm the requested version and run the checks in
[Contributing](CONTRIBUTING.md). Validate the global Skills from the
repository root.

```sh
nix develop '.#ci' --command gh skill publish --dry-run
```

## 2. Publish one version

Check for local changes after the checks.

```sh
git status --short
```

If the output is empty, replace `vX.Y.Z` with the requested version.
Push only if tag creation succeeds.

```sh
git tag vX.Y.Z
git push --no-follow-tags origin refs/tags/vX.Y.Z
```

If the push fails, check the remote tag and workflow run before retrying.
Never move or delete a published tag.

## 3. Verify publication

Check the [release workflow](.github/workflows/release.yaml) for the tag.
It verifies the commit is on main, checks the flake, runs the Skill packaging
dry run and creates a GitHub Release with generated notes. It does not run
a separate Skill publication. Confirm the release points to the reviewed
commit and the notes cover the intended changes.
