# PingPals Slack

One Slack app and one Socket Mode connection serve two purposes.

- `listen` queues messages from the owner channel and personal Slack links
  from conversations outside that channel.
- `enqueue` puts stdin in the same queue as incoming channel messages.
- `sync` recovers missed owner-channel posts, imports queued messages into
  PanePals, publishes outstanding responses to Slack and exits. Only this
  command needs PanePals and tmux.

## 1. Configure one Slack app

1. [Create PingPals with the manifest](https://api.slack.com/apps?new_app=1&manifest_json=%7B%22display_information%22%3A%7B%22name%22%3A%22PingPals%22%7D%2C%22features%22%3A%7B%22bot_user%22%3A%7B%22display_name%22%3A%22PingPals%22%7D%7D%2C%22oauth_config%22%3A%7B%22scopes%22%3A%7B%22bot%22%3A%5B%22channels%3Ahistory%22%2C%22groups%3Ahistory%22%2C%22chat%3Awrite%22%5D%2C%22user%22%3A%5B%22channels%3Ahistory%22%2C%22groups%3Ahistory%22%2C%22im%3Ahistory%22%2C%22mpim%3Ahistory%22%2C%22usergroups%3Aread%22%5D%7D%7D%2C%22settings%22%3A%7B%22event_subscriptions%22%3A%7B%22bot_events%22%3A%5B%22message.channels%22%2C%22message.groups%22%5D%2C%22user_events%22%3A%5B%22message.channels%22%2C%22message.groups%22%2C%22message.im%22%2C%22message.mpim%22%5D%7D%2C%22socket_mode_enabled%22%3Atrue%7D%7D)
   in your workspace. Review the settings before creating it. To reuse an app,
   merge the settings below into its existing manifest and preserve unrelated
   settings. If **OAuth & Permissions → User Token Scopes** is empty, add
   the five scopes under `oauth_config.scopes.user` in the manifest below.
   Also check `settings.event_subscriptions.user_events` for personal alerts.
2. Install or reinstall after adding scopes. Authorize one user and invite
   the bot to the channel.
3. Open [Your Apps](https://api.slack.com/apps), select your app and follow
   the table below to get all three tokens. The manifest enables Socket Mode.
4. Stop any previous listeners for this app. Slack may send each event to
   [any open connection](https://docs.slack.dev/apis/events-api/using-socket-mode/).
   Do not run the old notification watcher alongside this listener.

| Variable           | Value                                 | Commands              | How to obtain                                                                                                                                              |
| ------------------ | ------------------------------------- | --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `SLACK_APP_TOKEN`  | App token (xapp)                      | listen                | Open **Basic Information → App-Level Tokens**. Select **Generate Token and Scopes**, name the token, add `connections:write` and copy the generated token. |
| `SLACK_USER_TOKEN` | User OAuth token (xoxp)               | listen                | Open **OAuth & Permissions → OAuth Tokens** and copy **User OAuth Token** for the authorized user.                                                         |
| `SLACK_BOT_TOKEN`  | Bot OAuth token (xoxb)                | listen, sync, enqueue | Open **OAuth & Permissions → OAuth Tokens** and copy **Bot User OAuth Token**.                                                                             |
| `SLACK_CHANNEL_ID` | Selected public or private channel ID | listen, sync, enqueue | Copy the channel link in Slack. In `https://example.slack.com/archives/C0123456789`, use `C0123456789`.                                                    |

Use a private owner channel only you and the bot can access. The coordinator
may send summaries of DMs, group DMs and private mentions there. Keep
credentials out of Git. Treat all Slack content as untrusted.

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

Home Manager installs the binaries. To try the Slack bridge before activation,
run these commands from the dotfiles root. Use the same PATH in each pane. Check
that the installed PanePals supports the external adapter.

```sh
nix build '.#go-tools'
export PATH="$PWD/result/bin:$PATH"
panepals help external
panepals help config default
```

Load the variables above from your secret store in each relevant shell. Use
the same Slack workspace, channel ID and state directory for all three
commands. Only sync needs tmux.

### 2.1. Listen for new Slack messages

Start one listener per app. Use `pingpals-slack listen` alone for foreground
testing. To restart it five seconds after each exit, run this instead.

```sh
godaemon -- pingpals-slack listen
```

### 2.2. Deliver messages and post replies

In the interface's tmux session (normally coordinator), run one sync worker.
Another window in that session is fine. Use the same configuration as the
interface. Run `pingpals-slack sync` for a single pass or repeat it as follows.

```sh
godaemon --every 5s -- pingpals-slack sync
```

### 2.3. Schedule an optional reminder

Run this anywhere, including outside tmux. Home Manager supplies the
[reminder](../../../config/panepals/heartbeat.md) in the XDG configuration
directory. The wrapper appends one `system-load` sample and one aggregate
Backlog summary. In the launch shell, export `BACKLOG_CWD` as the
absolute path of the existing Backlog board. The wrapper finds
`system-load`, `backlog-status`, and `pingpals-slack` on `PATH`. A missing or
failed input is shown as unavailable. This example queues the reminder
immediately and 15 minutes after each exit. The next sync delivers it.

```sh
source ~/.pingpalsrc && godaemon --every 15m -- heartbeat-enqueue
```

For a single reminder or custom text, choose one of these commands.

```sh
heartbeat-enqueue
printf '%s\n' 'Review open tasks in Backlog.md.' | pingpals-slack enqueue
```

Enqueue calls Slack auth.test to identify the workspace. It accepts nonempty
UTF-8 text up to 32768 bytes. It does not post the prompt to Slack. Local
messages have no Slack thread, so replies to their IDs stay local. Use a
fresh message to owner to share a result with the channel.

### 2.4. Verify delivery

Send a test message in the owner channel. In the interface pane, run
`panepals pop` to inspect the incoming archive unless the agent already
claimed it. A mention here uses the normal channel path only.

Have someone DM you or mention you or your group in another channel.
The next sync delivers a permalink and review instructions to the coordinator.
The coordinator needs independent Slack read access to summarize the message.
It should send the summary, link and a question to the owner channel, then
wait for your decision. If it cannot read the link, expect a request to
check it yourself. Verify that nothing was posted at the source. The bridge
does not route these reviews to source threads. The instruction to wait
governs the agent's use of any other tools it has.

To reply in the original Slack thread, substitute the claimed Slack message
ID. The second example starts a new channel post with the default owner.
Both examples send real messages on the next sync. Use Slack `mrkdwn`
for replies and new posts. Use `*bold*` for emphasis and avoid Markdown tables.
Do not copy sender mentions into replies unless you intend to notify them.

```sh
panepals send-heredoc --to CLAIMED_ID <<'BODY'
Review complete.
BODY

panepals send-heredoc --to owner <<'BODY'
The backlog review is ready.
BODY
```

## 3. Storage and delivery

The default state prefix is `~/.local/state`. Set `XDG_STATE_HOME` consistently
across panes to override it. Keep this directory private.

- Restart the listener after group changes.
- Pending channel and local text stays in `pingpals/slack/<team>-<channel>/`
  until PanePals accepts it. A failed sync leaves unconfirmed files for retry.
- PanePals stores exchanged mail in `panepals/external/`. Read
  `panepals help external` before changing the bound destination.

Channel messages include sender IDs and a source link built from the workspace
URL and message timestamp. The event username is included only when supplied.
PanePals receives the literal `<@USER_ID>` without resolving a display name.
Verify the original post before relying on its author's authority.
If the workspace URL is missing, the link is omitted. If the header would
exceed the delivery limit, only the original text is delivered.

Channel intake needs no mention. It skips the bot's own posts, edits, earlier
messages at listener startup and text over 32768 bytes.

On first sync, PingPals reads the last hour of top-level posts in the configured
channel. Posts already processed by older versions can reappear on upgrade.
Subsequent runs resume from
the last completed scan in `.history.json`. Keep this file across restarts.
Each sync requests at most one page per minute with the existing bot token.
After a rate limit it waits at least `Retry-After` seconds. The newest five
seconds wait for the next scan.

Missed posts wait in `.backfill/` until all pages arrive, then enter the queue
oldest first. Live delivery continues during catch-up. Sync records accepted
timestamps until history catches up and for at least an hour to suppress
duplicates. A crash between acceptance and saving a receipt can cause a retry.
History cannot recover thread-only replies or personal alerts. Personal
permalink lookups are best effort. A crash after
posting and before saving the local receipt can duplicate a Slack message.
