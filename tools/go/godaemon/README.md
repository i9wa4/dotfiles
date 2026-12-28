# godaemon

Run a command immediately and again after each exit. The default delay is five
seconds. Each command runs in the foreground with empty stdin and inherited
stdout and stderr. Arguments are passed directly without a shell. A nonzero
exit is logged and retried. Only use this for commands safe to repeat.

```sh
source ~/.pingpalsrc && godaemon --every 15m -- heartbeat-enqueue
godaemon -- pingpals-slack listen
godaemon --every 5s -- pingpals-slack sync
```

See
[the reminder setup](../pingpals-slack/README.md#23-schedule-an-optional-reminder).
Only sync needs the interface tmux session. Each supervisor runs one child at a
time. Detach to keep it running. Ctrl-C or SIGTERM stops the supervisor and its
direct children. See the [Slack setup](../pingpals-slack/README.md) for tokens
and channel selection.
