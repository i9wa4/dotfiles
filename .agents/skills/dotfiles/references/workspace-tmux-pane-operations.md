# tmux pane operations

Use PanePals messaging to contact agents. Only inspect or
control a terminal within the authorized task. Never use pane input, buffers
or another shell to work around a denied command. Follow the
[command approval process](agent-command-approval-design.md).

## 1. Verify the target

Run each command separately on the intended server. Replace `%33` with the requested
pane ID. Use the same socket for every command.

```sh
tmux display-message -p '#{socket_path} #{session_id} #{window_id} #{pane_id}'
tmux list-panes -s -F '#{session_id} #{window_id} #{pane_id} #{@panepals_role} #{pane_current_command}'
tmux display-message -p -t %33 '#{socket_path} #{session_id} #{window_id} #{pane_id} #{pane_pid} #{pane_current_command}'
```

Check the session, pane and foreground process before reading or sending.
Recheck after a restart, pane replacement or process change. If the target
is missing or ambiguous, stop. A matching title, role or directory alone
cannot identify a replacement or recover the missing pane's output.

## 2. Monitor a running command

```sh
tmux capture-pane -p -t %33 -S -20
```

This prints up to 20 lines of history plus the visible screen. Limit reads
to the needed pane and avoid sharing secrets. For parallel jobs, track each
pane separately. Recheck at intervals appropriate to the job. Leave the
foreground process alone. Verify an exit status, test report or expected
artifact before reporting success. A quiet screen or prompt is inconclusive.

## 3. Send authorized terminal input

Confirm the target is an idle shell with an empty prompt and the command
itself is authorized. Send literal text, inspect the pending line, then
submit only if the target and text still match.

```sh
tmux send-keys -t %33 -l -- 'pwd'
tmux capture-pane -p -t %33
tmux send-keys -t %33 Enter
```

Verify the result before sending anything else. Stop if the process changes
or the result is unclear. Leave startup and session recovery to the user.
