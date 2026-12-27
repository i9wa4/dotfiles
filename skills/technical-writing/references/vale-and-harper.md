# Check English prose

Use Vale for style and consistent terms, Harper for grammar and spelling,
and rumdl for Markdown structure. Review English sections separately in
mixed-language files. Keep Japanese labels and intentional product names.

## 1. Run a focused check

```sh
vale --config ~/.vale.ini README.md
harper-cli lint --format compact README.md
```

For automated review use `harper-cli lint --format json README.md`.
For editor feedback use `harper-ls --stdio`.

Home Manager installs both tools and links `~/.vale.ini` to the Nix store.
Edit `config/vale/.vale.ini` in dotfiles and run `nix run '.#switch'`
after setup. Project-specific rules belong in the project.

## 2. Decide what to change

Fix findings that improve clarity without changing meaning. Keep commands,
paths, API names, code and identifiers exact. Add vocabulary for recurring
false positives and ignore conflicting style advice. Tune rules against
real documents before making them blocking checks.

Avoid AI detectors and humanizers. Check facts, remove filler and prefer
concrete verbs.
