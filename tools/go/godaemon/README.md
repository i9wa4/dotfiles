# godaemon

Run a command immediately and again after each exit. The default delay is five
seconds. Each command runs in the foreground with empty stdin and inherited
stdout and stderr. Arguments are passed directly without a shell. A nonzero
exit is logged and retried. Only use this for commands safe to repeat.

```sh
godaemon --every 15m -- heartbeat-enqueue
```

Run the optional reminder in the bound interface session. The Slack adapter
runs separately in its own pane with `panepals adapter slack` and handles
reconnection and sync itself. See `panepals help external` for setup.
