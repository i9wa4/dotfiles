# Clipboard Strategy

## 1. Copy from Ubuntu to a Mac

In Neovim inside the remote tmux session, yank a distinctive line with
`yy`. Paste into a local Mac app with Command-V to verify the entire path.
For the reverse direction, use the Mac terminal's paste action in insert
mode. A remote tmux buffer can contain different text from the Mac clipboard.

- `config/nvim/nvim/init.lua` sets `unnamedplus` and selects the tmux
  clipboard provider on both hosts. Ordinary yanks use the `+` register.
- `config/vim/vimrc` keeps Vim's default registers. Use tmux copy mode
  when Vim has no clipboard provider.
- `config/tmux/tmux.conf` enables `set-clipboard` and `allow-passthrough`.
  Remote tmux sends clipboard writes over SSH through local tmux. The
  outer Mac terminal must accept OSC 52 writes.

## 2. Troubleshooting

Use harmless test text. The following checks can replace the clipboard.
Start in local macOS tmux, then repeat in remote Ubuntu tmux.

```sh
tmux show-options -s set-clipboard
tmux show-options -p -A allow-passthrough
printf 'clipboard test from %s' "$(hostname)" | tmux load-buffer -w -
tmux save-buffer -
```

Both options should be `on`. After each test, compare the tmux buffer
with what pastes into a Mac app.

- If local tmux has the text but the Mac does not, check the terminal's
  OSC 52 permission and tmux terminal capabilities.
- If only the remote test fails, check both tmux layers and whether the
  local SSH pane accepts the remote clipboard sequence.
- If both tests work, yank again in Neovim and inspect `:set clipboard?`,
  `:reg +` and `:checkhealth vim.provider`. Check `tmux save-buffer -`
  in that session to see whether the yank reached tmux.

To resend the current tmux buffer, run
`tmux save-buffer - | tmux load-buffer -w -`.
