# vde-layout Internals

Short reference for vde-layout config resolution and preset structure.

## 1. Config Resolution

- Home Manager puts the pinned `vde-layout` from `nix-overlay` on PATH.
  Use `command -v vde-layout` to check which binary the shell selects.
- Config loaded from `$VDE_CONFIG_PATH` env var, or default XDG path:
  `$XDG_CONFIG_HOME/vde/layout.yml` or `$HOME/.config/vde/layout.yml`
- `$XDG_CONFIG_HOME/vde` is Home Manager-managed; the layout file resolves to
  `dotfiles/config/vde/layout.yml`

## 2. Main control plane

`vde-layout main` arranges the current tmux window for `caffeinate`, the
Backlog browser, and `vde-monitor`. In interactive Zsh, `vm` expands to this
command.

## 3. Key Behavioral Notes

- Env var references in command strings are NOT interpolated by vde-layout —
  they are passed as-is to `tmux send-keys` and expanded by the destination
  pane's shell
- `delay` sets how long to wait before sending a pane command, in milliseconds.
