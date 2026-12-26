# Releasing dotfiles

## 1. Check the release

Confirm the requested version and run the checks in
[Contributing](CONTRIBUTING.md). Validate the global Skills from the
repository root.

```sh
nix develop '.#ci' --command gh skill publish --dry-run
```

## 2. Publish one version

Start from a clean checkout of the reviewed `main` commit after CI passes.
Set `tag` to the requested version (`vX.Y.Z`). Push only that annotated tag.

```sh
(
  set -eu
  tag=''
  : "${tag:?Set tag to the requested version}"
  test -z "$(git status --porcelain)"
  git fetch --no-tags origin refs/heads/main
  commit=$(git rev-parse HEAD)
  test "$commit" = "$(git rev-parse FETCH_HEAD)"
  git tag -a "$tag" -m "$tag" "$commit"
  git push --no-follow-tags origin "refs/tags/$tag:refs/tags/$tag"
)
```

If the push fails, check the remote tag and workflow run before retrying.
Never move or delete a published tag.

## 3. Verify publication

Check the [release workflow](.github/workflows/release.yaml) for the tag.
It verifies the commit is on main, checks the flake, runs the Skill packaging
dry run and creates a GitHub Release with generated notes. It does not run
a separate Skill publication. Confirm the release points to the reviewed
commit and the notes cover the intended changes.
