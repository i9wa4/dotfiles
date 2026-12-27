# dotfiles

[![CI](https://github.com/i9wa4/dotfiles/actions/workflows/ci.yaml/badge.svg)](https://github.com/i9wa4/dotfiles/actions/workflows/ci.yaml)

Personal Nix configuration for macOS (Apple Silicon) and Ubuntu 24.04 LTS.

[Machine setup](.agents/skills/dotfiles/references/machine-operations.md)

## 1. Video thumbnails

```sh
video-thumbnail --path movie.mp4 --time 1:00 --text '["有線イヤホン","への回帰"]'
```

Use `MM:SS` or `HH:MM:SS` and one to three lines. The command writes a
1280×720 PNG beside the video and replaces an existing PNG only on success.
It uses Nix to fetch FFmpeg, ImageMagick and UDEV Gothic Bold on demand.
