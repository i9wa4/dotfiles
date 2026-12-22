# godaemon

Run a command immediately and again after each exit. The default delay is five
seconds. Each command runs in the foreground with empty stdin and inherited
stdout and stderr. Arguments are passed directly without a shell. A nonzero
exit is logged and retried. Only use this for commands safe to repeat.

```sh
godaemon --every 30m -- panepals heartbeat --from owner --to coordinator
godaemon -- pingpals-slack listen
godaemon --every 5s -- pingpals-slack sync
```

Run each command in its own tmux pane. Each supervisor runs one child at a
time. Detach to keep it running. Ctrl-C or SIGTERM
stops the supervisor and its direct children. See the
[Slack setup](../pingpals-slack/README.md) for tokens and channel selection.
