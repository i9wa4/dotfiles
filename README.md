# dotfiles

[![CI](https://github.com/i9wa4/dotfiles/actions/workflows/ci.yaml/badge.svg)](https://github.com/i9wa4/dotfiles/actions/workflows/ci.yaml)

Personal Nix configuration for macOS (Apple Silicon) and Ubuntu 24.04 LTS.

[Machine setup](.agents/skills/dotfiles/references/machine-operations.md)

## 1. Cache maintenance

Run `nix run '.#cleanup'` to run uv's native cache prune with its normal cache
configuration. It reports the measured primary uv cache directory's allocated
KiB before and after. uv can prune cached environments, so later runs may
download dependencies or recreate environments.
