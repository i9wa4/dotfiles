# PingPals

Queue Slack links for incoming DMs, group DMs and channel messages that
mention you or one of your user groups. PingPals checks Slack text locally,
including thread replies and edits. It stores only URLs and skips your own
posts and channel-wide mentions.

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
activation, run `nix build .#go-tools` and use `./result/bin/pingpals`.

```sh
# In a terminal with both tokens in its environment
pingpals watch slack

# In another terminal, without credentials
pingpals pop slack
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
