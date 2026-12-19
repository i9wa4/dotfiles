{
  # Lazygit configuration (terminal UI for git)
  # cf. https://github.com/jesseduffield/lazygit/blob/master/docs/Config.md
  programs.lazygit = {
    enable = true;
    settings = {
      gui.scrollHeight = 15;
      customCommands = [
        {
          key = "<c-g>";
          context = "files";
          output = "terminal";
          # Keep stdin on the terminal for the editor. Git reads the draft from fd 3.
          command = ''
            git diff --cached --no-ext-diff |
              {
                msg=$(codex exec --ephemeral --sandbox read-only --model gpt-6.2-sol \
                  --config model_reasoning_effort=low \
                  --config approval_policy=never \
                  'Write a one-line conventional commit message only.') && printf '%s\n' "$msg"
              } |
              (git commit -e -F /dev/fd/3 3<&0 </dev/tty)
          '';
        }
      ];
    };
  };
}
