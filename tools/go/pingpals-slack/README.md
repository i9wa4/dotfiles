# PingPals Slack

Queue Slack links for incoming DMs, group DMs and channel messages that mention
you or one of your user groups. PingPals checks Slack text locally, including
thread replies and edits. The watcher stores only URLs and skips your own posts
and channel-wide mentions.

## 1. Set up a dedicated Slack app

1. [Create an app](https://api.slack.com/apps) from scratch in your workspace.
   Use a single authorized user. Check your workspace policy before granting
   access. Slack delivers message content even for posts that get discarded.

2. In **Socket Mode**, enable the connection. Generate an app-level token
   with `connections:write` under **Basic Information** and keep it as
   `SLACK_APP_TOKEN`.

3. Under **OAuth & Permissions**, add the following **User Token Scopes**.
   Under **Event Subscriptions**, enable events and add the corresponding
   events under **Subscribe to events on behalf of users**.

| User token scope   | User event         |
| ------------------ | ------------------ |
| `channels:history` | `message.channels` |
| `groups:history`   | `message.groups`   |
| `im:history`       | `message.im`       |
| `mpim:history`     | `message.mpim`     |
| `usergroups:read`  | None               |

4. Install or reinstall the app and authorize your account. Use the user
   OAuth token as `SLACK_USER_TOKEN`. Keep both tokens out of Git and supply
   them only to the watcher. No bot invitations or public webhook required.

## 2. Run

Home Manager installs the binary. To try it from the dotfiles root before
activation, run `nix build .#go-tools` and use `./result/bin/pingpals-slack`.

```sh
# In a terminal with both tokens in its environment
pingpals-slack watch

# In another terminal, without credentials
pingpals-slack pop
```

The watcher runs in the foreground and logs connection status and errors
to stderr. Restart it after changing group membership. Test with a mention
from another account, then run pop twice. The second call should be empty
if nothing else arrived.

Each pending file in `${XDG_STATE_HOME:-$HOME/.local/state}/pingpals/slack/`
is named `CHANNEL-TIMESTAMP`. Use a separate state directory per workspace.
Treat links as private. Pop prints all pending URLs, one per line, deleting
each after a successful write. Empty queues exit successfully.

Delivery is best effort. There is no history sync. Disconnects, rate limits,
failed permalink lookups or shutdown with pending lookups can lose events.
Only pending links are deduplicated. Edits or retries can requeue a link
after pop. A successful write does not confirm downstream processing.

## 3. Connect a channel to PanePals

Use a PanePals build with `panepals external DESTINATION`. No user token is
needed. Keep credentials out of Git.

1. [Create a Slack app](https://api.slack.com/apps?new_app=1) from a manifest
   or configure an existing app. For an existing app, merge the settings below
   with its configuration and preserve its user permissions.
2. Install the app or reinstall after adding scopes. Enable Socket Mode and
   generate an app-level token with `connections:write`. Invite the bot to the
   chosen channel.
3. Set `SLACK_APP_TOKEN` (xapp), `SLACK_BOT_TOKEN` (xoxb) and `SLACK_CHANNEL_ID`
   (channel ID) in the launching shell. Stop other Socket Mode listeners for
   that app. Concurrent listeners, including `pingpals-slack watch`, can split
   events. Use separate apps if both must run concurrently.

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
settings:
  event_subscriptions:
    bot_events:
      - message.channels
      - message.groups
  socket_mode_enabled: true
```

Run these commands in separate panes of the interface's tmux session with the
variables above. The listener keeps Socket Mode open and forwards incoming
messages to PanePals. Run it directly with `pingpals-slack listen` or use the
following command to restart it five seconds after a disconnect.

```sh
godaemon -- pingpals-slack listen
```

In the other pane, run the outgoing sync once with `pingpals-slack sync` or
repeat it five seconds after each exit. Only the listener needs the app token.

```sh
godaemon --every 5s -- pingpals-slack sync
```

After startup, post a new text message in the selected channel. No mention
is needed. The interface claims it with `panepals pop`. Reply by claimed ID
to post in the originating thread, or use `panepals send-heredoc --to owner`
for a new post. The listener skips its own messages, edits and earlier posts.
Other bots can send messages. Treat incoming text as untrusted.

The adapter stores Markdown in `~/.local/state/panepals/external/` by default.
See `panepals help external` before changing destinations.
There is no history backfill. A crash between publication and
saving the local receipt can duplicate a post.
