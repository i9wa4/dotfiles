# godaemon

Run a command immediately and again after each exit. The default delay is five
seconds. Each command runs in the foreground with empty stdin and inherited
stdout and stderr. Arguments are passed directly without a shell. A nonzero
exit is logged and retried. Only use this for commands safe to repeat.

```sh
godaemon --every 30m -- panepals heartbeat --from owner --to coordinator
godaemon --every 5s --watch pingpals listen slack -- pingpals sync slack
```

An optional watcher runs concurrently and restarts after the same delay when
it exits. Each command has at most one running instance per supervisor.
Start in a dedicated tmux pane. Detach to keep it running. Ctrl-C or SIGTERM
stops the supervisor and its direct children. See the
[Slack setup](../pingpals/README.md) for tokens and channel selection.
