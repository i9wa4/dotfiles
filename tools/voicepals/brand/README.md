# VoicePals brand

![VoicePals](voicepals-logo.svg)

The Action Button turns a phone into a walkie-talkie. The preview shows
a voice command becoming a message for PanePals.

- Icon for Slack ([SVG](voicepals-icon.svg),
  [512 × 512 PNG](voicepals-icon.png))
- Logo ([SVG](voicepals-logo.svg), [2005 × 512 PNG](voicepals-logo.png))
- Preview ([SVG](social-preview.svg), [1280 × 640 PNG](social-preview.png))

The preview embeds the `terminal` group from the
[PanePals icon](https://github.com/i9wa4/tmux-panepals/blob/main/docs/brand/panepals-icon.svg).
Keep the `radio` and `wordmark` groups identical across SVGs.

Regenerate the PNGs from this directory with Inkscape.

```sh
inkscape voicepals-icon.svg -h 512 -o voicepals-icon.png
inkscape voicepals-logo.svg -h 512 -o voicepals-logo.png
inkscape social-preview.svg -o social-preview.png
```
