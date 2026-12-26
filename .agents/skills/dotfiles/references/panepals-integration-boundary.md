# PanePals Integration Boundary

Dotfiles selects the PanePals binary and matching Skills from the same
flake input. The updater follows stable releases of `i9wa4/tmux-panepals`
and preserves an exact candidate commit. Check the installed binary before
troubleshooting a machine. A new pin takes effect after activation.

PanePals owns routing, role instructions, mailbox state and approvals.
Read `panepals help config default` for the complete built-in policy.
A custom `panepals.md` replaces that policy. Start from a full copy and
select it consistently across clients. Starting a client is independent
of configuration selection. Read the complete POP result for role policy.

## 1. Optional tmux status integration

The second status row in `config/tmux/tmux.conf` runs these commands
in the same server context.

```sh
panepals get-status --refresh >/dev/null
panepals get-status --oneline
```

The shell passes the socket and server PID and clears `TMUX_PANE`.
The renderer still runs when refresh fails or is busy. Check stderr in
that server before treating a cached value as current. Redraws do not
schedule refreshes for detached clients. Status visibility grants no
routing authority. See `panepals help get-status` for the installed
contract.

## 2. Optional top-level external channel

Use the [PingPals Slack guide](../../../../tools/go/pingpals-slack/README.md)
for setup, queue locations and retry behavior. Check `panepals help external`
before changing a binding.

- PanePals owns the local mailbox and correlates requests with replies.
- `pingpals-slack listen` queues live Slack events. `pingpals-slack sync`
  runs in the interface's tmux session, imports pending messages,
  recovers missed top-level owner-channel posts and sends outgoing replies.
- `godaemon` supervises the listener and schedules one-shot sync runs.
  Run only one sync worker per binding.

Preserve the queue, receipts and history checkpoint across restarts.
History cannot recover thread-only replies or personal alerts.
An interrupted delivery can repeat. Check the original Slack post and
sender before relying on their authority. Local acceptance does not prove
Slack delivery or human receipt. Only an exact decision for the pending
scope authorizes an action.

For older installations with `channel-sync` and `channel-report-heredoc`,
use the [legacy binding procedure and isolated trial results][legacy].
Keep the binding and history until migration is verified. Follow the
[cutover guide](panepals-cutover.md) for rollback.

[legacy]: https://github.com/i9wa4/dotfiles/blob/07cadf89c835b52e9b8775e822e623e0cfad63a7/.agents/skills/dotfiles/references/panepals-integration-boundary.md#2-optional-top-level-external-channel
