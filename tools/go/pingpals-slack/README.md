# PingPals Slack

One Slack app and one Socket Mode connection serve two purposes.

- `listen` queues personal notification links and saves text from the selected
  channel for PanePals. A mention in that channel can trigger both actions.
- `pop` prints and removes queued personal links. It needs no credentials.
- `sync` imports pending channel messages into PanePals, publishes outstanding
  responses to Slack and exits. Only this command needs PanePals and tmux.

## 1. Configure one Slack app

1. [Create PingPals with the manifest](https://api.slack.com/apps?new_app=1&manifest_json=%7B%22display_information%22%3A%7B%22name%22%3A%22PingPals%22%7D%2C%22features%22%3A%7B%22bot_user%22%3A%7B%22display_name%22%3A%22PingPals%22%7D%7D%2C%22oauth_config%22%3A%7B%22scopes%22%3A%7B%22bot%22%3A%5B%22channels%3Ahistory%22%2C%22groups%3Ahistory%22%2C%22chat%3Awrite%22%5D%2C%22user%22%3A%5B%22channels%3Ahistory%22%2C%22groups%3Ahistory%22%2C%22im%3Ahistory%22%2C%22mpim%3Ahistory%22%2C%22usergroups%3Aread%22%5D%7D%7D%2C%22settings%22%3A%7B%22event_subscriptions%22%3A%7B%22bot_events%22%3A%5B%22message.channels%22%2C%22message.groups%22%5D%2C%22user_events%22%3A%5B%22message.channels%22%2C%22message.groups%22%2C%22message.im%22%2C%22message.mpim%22%5D%7D%2C%22socket_mode_enabled%22%3Atrue%7D%7D)
   in your workspace. Review the settings before creating it. To reuse an app,
   merge the settings below into its existing manifest and preserve unrelated
   settings.
2. Install or reinstall after adding scopes. Authorize one user. Copy both
   OAuth tokens from **OAuth & Permissions**. Invite the bot to the channel.
3. Under **Basic Information**, generate an app-level token with
   `connections:write`. Socket Mode is enabled by the manifest.
4. Stop any previous listeners for this app. Slack may send each event to
   [any open connection](https://docs.slack.dev/apis/events-api/using-socket-mode/).
   Do not run the old notification watcher alongside this listener.

| Variable           | Value                                 | Commands     |
| ------------------ | ------------------------------------- | ------------ |
| `SLACK_APP_TOKEN`  | App token (xapp)                      | listen       |
| `SLACK_USER_TOKEN` | User OAuth token (xoxp)               | listen       |
| `SLACK_BOT_TOKEN`  | Bot OAuth token (xoxb)                | listen, sync |
| `SLACK_CHANNEL_ID` | Selected public or private channel ID | listen, sync |

Keep credentials out of Git. User events can expose message content beyond the
selected channel. The listener checks messages locally for DMs, group DMs and
mentions of you or your groups. It discards other personal notifications.
Only the configured channel feeds PanePals. Treat incoming text as untrusted.

The [creation link](https://docs.slack.dev/app-manifests/) uses these settings.

```yaml
display_information:
  name: PingPals
features:
  bot_user:
    display_name: PingPals
oauth_config:
  scopes:
    bot:
    - channels:history
    - groups:history
    - chat:write
    user:
    - channels:history
    - groups:history
    - im:history
    - mpim:history
    - usergroups:read
settings:
  event_subscriptions:
    bot_events:
    - message.channels
    - message.groups
    user_events:
    - message.channels
    - message.groups
    - message.im
    - message.mpim
  socket_mode_enabled: true
```

## 2. Run in separate panes

Home Manager installs the binaries. To try them before activation, run
`nix build .#go-tools` at the dotfiles root and put `result/bin` on PATH.
Use a PanePals build with `panepals external DESTINATION`.

Start `pingpals-slack listen` on its own or use the following command to
restart it five seconds after an exit.

```sh
godaemon -- pingpals-slack listen
```

In a second pane of the interface's tmux session, run `pingpals-slack sync`
once or use the following command for repeated passes.

```sh
godaemon --every 5s -- pingpals-slack sync
```

After startup, have someone mention you in the selected channel. Run
`pingpals-slack pop` to see the permalink. A second pop should be empty if
nothing else arrived. The interface claims the text with `panepals pop`.
Reply by claimed ID to post in the originating thread. Use
`panepals send-heredoc --to owner` for a fresh channel post.

## 3. Storage and delivery

The default state prefix is `~/.local/state`. Set `XDG_STATE_HOME` consistently
across panes to override it. Keep this directory private.

- Personal links remain in `pingpals/slack/`. The previous
  `pingpals watch slack` and `pingpals pop slack` commands are now
  `pingpals-slack listen` and `pingpals-slack pop`. Restart the listener after
  group membership changes.
- Pending channel text stays in `pingpals/slack/<team>-<channel>/` until
  PanePals accepts it. A failed sync leaves unconfirmed files for retry.
- PanePals stores exchanged mail in `panepals/external/`. Read
  `panepals help external` before changing the bound destination.

Channel intake needs no mention. It skips the bot's own posts, edits, earlier
messages and text over 32768 bytes. There is no history backfill. Disconnects
can lose events. Personal permalink lookups are best effort. A crash after
posting and before saving the local receipt can duplicate a Slack message.
