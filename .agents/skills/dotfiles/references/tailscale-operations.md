# Tailscale operations

Keep local access available. A service change can interrupt SSH. Only the
operator runs [system commands](machine-operations.md#6-daily-usage).

- `nix run '.#switch'` applies Home Manager and leaves the daemon alone.
- On macOS, `nix run '.#switch-darwin'` manages the launchd job. Leave
  `/etc/resolver/ts.net` to `tailscaled` for both MagicDNS addresses. Keep
  backups outside `/etc/resolver` and global DNS override off.
- On Ubuntu, `nix run '.#switch-ubuntu'` restarts the daemon when its unit
  or store path changes. Both system commands start a stopped service.

## 1. First Setup

After the system command, run `tailscale status`. If the daemon is
unreachable, start the installed service and check again.

- macOS — `sudo launchctl kickstart system/com.tailscale.tailscaled`
- Ubuntu — `sudo systemctl start tailscaled.service`

On a new machine, sign in as below and check Tailnet Lock before use.

## 2. Sign in Again

For a logged-out machine, run `sudo tailscale up`. For an expired device
key, first arrange local or alternate access because reauthentication can
drop the connection. Then use `sudo tailscale up --force-reauth`. Open the
printed URL, sign in and confirm with `tailscale status`.

## 3. Tailnet Lock for three intended devices

Only the operator changes Tailnet Lock. A switch never touches it.
Signing permits a node to join. Grants or ACLs control traffic.
Read the [guide][guide] and [CLI reference][cli] before acting.

[guide]: https://tailscale.com/docs/features/tailnet-lock
[cli]: https://tailscale.com/docs/reference/tailscale-cli/lock

### 3.1. Checks for every change

- Check plan, Owner/Admin/IT admin role, client versions and signer
  eligibility. Device Approval conflicts with Tailnet Lock.
- Check **Device management**, **Machines** and `tailscale lock status`.
  If enabled, [add or replace](#33-add-or-replace-a-machine) without
  initializing again. Require exactly three intended devices outside
  approved transitions. Stop on stale, unknown or unexpected locked-out
  entries. Resolve each separately with the operator and recheck.
- Keep keys, identities, hostnames, generated commands and secrets out of
  chat, screenshots, logs, issues and the repository.
- **Before each action**, obtain separate human approval for the exact
  target and command or UI action. Repeat verification and approval if
  either changes. Stop on errors or mismatches.
- **After each change**, compare the trusted keys on every CLI client.
  For other clients use the app and **Machines**. Verify expected membership,
  lock state and permitted peer access before continuing.

Read each signer's `tlpub:` on that device via `tailscale lock status` or
**Settings > Settings tab > Tailnet Lock > Manage > Tailnet Lock Key** on
supported Apple clients. Bind it to the device independently of generated
commands. Stop if unavailable. A `nodekey:` identifies the node.

### 3.2. Initial activation

1. Verify all three devices. Choose at least two distinct eligible signers,
   including one with working `lock add` and `lock remove` CLI support.
   Arrange private, backed-up storage for one-time secrets before proceeding.
2. In **Device management > Enable Tailnet Lock > Add signing nodes**,
   select the signers. Review `--gen-disablements`, optional support recovery
   via `--gen-disablement-for-support` and `--confirm` (skips confirmation).
3. Recheck the inventory. Match every key in the console's `tailscale lock init`
   against the locally verified set, each exactly once with no extras.
   With explicit approval, run it once on a selected CLI signer for the
   whole tailnet.
4. Save every `disablement-secret:` directly, without an agent or transcript.
   Verify backup retrieval. Without a secret or support copy, global
   recovery may be impossible. Verify enabled state and run the checks above.

### 3.3. Add or replace a machine

1. Authenticate the target. Confirm its **Locked out** entry and get approval
   for that entry and any temporary overlap. Inspect status after ordinary
   reauthentication before treating a device as new.
2. In **Machines > Sign machine**, compare the proposed `nodekey:` exactly
   with the signing command from `tailscale lock status` on the target.
   For app-only devices match the local account and identity to the entry.
   Stop if only a name or unverified URL identifies it.
3. Show the operator the entry, matched identity and exact signing action.
   Immediately after approval, use the generated URL or client flow on a
   trusted signer (QR on iOS only), or its exact CLI command
   `tailscale lock sign nodekey:... [tlpub:...]`. The optional key supports
   rotation. Signing does not grant signer authority.
4. Verify membership and permitted access. Keep the old device until any
   [signer transfer](#34-transfer-signing-authority) completes. Separately
   approve retirement and reconcile **Machines** to three devices.

### 3.4. Transfer signing authority

Use this for planned retirement or a lost signer **without suspected
compromise**. Keep the old key trusted until the successor passes a test.

1. Plan for at least two distinct eligible signers after removal. A smaller set
   requires explicit approval and a restoration plan. Always retain a
   distinct trusted signer with working key-management CLI access.
2. Arrange an approved signing test on an intended node needing a signature
   or an approved temporary node with a removal plan. Without a safe test,
   stop before changing keys.
3. Match the successor's locally observed `tlpub:` against **Machines** and
   the proposed key. Check existing trust. If absent, approve and run
   `tailscale lock add <successor-tlpub>` on a retained trusted CLI signer
   or, if necessary, the still-trusted retiring CLI signer. Stop if neither
   is available.
4. Verify membership. Have the successor sign the test node using the
   [identity and approval checks](#33-add-or-replace-a-machine). Verify
   access. Separately approve temporary node removal and recheck inventory.
5. Require a successful test, recount remaining keys and confirm the retained
   CLI signer can inspect and manage them. On that signer approve and run
   `tailscale lock remove <retired-tlpub>`. Keep default re-signing enabled.
   Verify trust and connectivity before separately approving device removal.
   Never retire the last trusted CLI signer.

### 3.5. Recovery

Stop routine replacement. Confirm independent access, surviving CLI signers,
inventory and availability of disablement secrets. Inspect
`tailscale lock status`, `tailscale lock log` and **Machines** filtered by
`property:locked-out`.

- **Lost signer without suspected compromise** — use the
  [transfer procedure](#34-transfer-signing-authority) from a surviving
  trusted CLI signer. If none survives, stop and plan global recovery.
- **Suspected compromise** — isolate suspect endpoints. Ordinary removal
  re-signs nodes. Use the
  [revocation procedure](https://tailscale.com/docs/reference/tailscale-cli/lock#lock-revoke-keys)
  below instead.

#### 3.5.1. Revoke compromised keys

1. Identify every affected key and plan access and fresh signatures for
   nodes that will lose authorization. Confirm enough distinct uncompromised
   trusted signers for co-signing. Otherwise stop for operator recovery.
2. Approve the exact keys and run `tailscale lock revoke-keys` with their
   space-separated `tlpub:` arguments on a clean trusted signer. For each
   co-sign, approve only the latest emitted command on a different clean
   trusted signer. Require more `--cosign` uses than revoked keys. Never
   reuse signers or stale output or invent a `--fork-from` value.
3. Replace only `--cosign` with `--finish` in the final command, obtain
   approval and run it. Recheck keys and locked-out nodes.
4. Never re-sign a suspect endpoint. Separately approve removal and trusted
   rebuild or replacement. Authenticate replacements as new identities.
   For each verified survivor or rebuilt device needing access, repeat
   [node verification and signing](#33-add-or-replace-a-machine) with a
   clean trusted signer. Keep recovery open until all three safe devices
   pass the checks, using independent access for unreachable nodes.

#### 3.5.2. Global disablement

Only if signing authority cannot be recovered, obtain explicit approval
to disable protection across the tailnet. Use **Device management > Disable
Tailnet Lock** or `tailscale lock disable <disablement-secret>` directly on
an unlogged operator terminal. Treat the used secret as public. Verify
disabled state, inventory and permitted access.

`tailscale lock local-disable` needs separate emergency approval. It changes
one node's validation and cannot restore signing authority. Re-enabling
requires fresh tailnet-wide approval, preflight and initialization with
new secrets.

## 4. Verify OpenSSH access

Use the OS OpenSSH service over the tailnet. Keep a local console and the
current session open. Before tightening access, confirm a fresh public-key
login from a peer and save the current service and firewall configuration.
Stop if either recovery path is missing.

- On macOS, check
  [Remote Login](https://support.apple.com/guide/mac-help/allow-a-remote-computer-to-access-your-mac-mchlp1066/mac),
  the permitted account and System Settings → General → Software Update. For
  daemon startup use the
  [launchd checks](#51-diagnose-before-recovery).
- On Ubuntu, follow the
  [Ubuntu OpenSSH guide](https://documentation.ubuntu.com/server/how-to/security/openssh-server/).
  Check `systemctl status ssh.socket ssh.service tailscaled.service` and
  `systemctl is-enabled ssh.socket ssh.service tailscaled.service`. A socket can
  start sshd on demand. Check the active listener as well as boot enablement.

### 4.1. Prepare key-only access

A switch leaves the [template](../../../../config/ssh/sshd_config.in) inert.
In a private copy, replace `@ACCOUNT@` with one literal non-root login.
Never install the placeholder. Test the full candidate with existing
[includes](https://man.openbsd.org/sshd_config.5) and Match blocks.
Most options use the first value but AllowUsers lines can accumulate.

```sh
sudo sshd -t -f ./candidate
sudo sshd -T -f ./candidate -C user=alice,host=peer,addr=192.0.2.1
```

Use local values for both address families, root and another account too.
Reject extra users or authentication methods. Check the firewall separately:
the template and tailnet grants cannot block direct LAN access. Run
`sudo sshd -t` before reload.

### 4.2. Verify and recover

For each host, record the revision and the following outcomes without
publishing addresses, credentials or machine identifiers.

1. Check the same node identity and peer reachability. An unchanged system
   activation should preserve the daemon PID and SSH session. Verify recovery
   after a stopped service and an upgrade with fallback access available.
2. Confirm a new key-based session over Tailscale. Verify that LAN access
   fails over IPv4 and IPv6 where available, and that password-only,
   keyboard-interactive, root and other-account access fail. Record
   unavailable cases separately.
3. After an operator-scheduled reboot, record any disk unlock prerequisite.
   Check peer access before interactive login or another system activation. In a
   fresh shell confirm GitHub authentication and SSH commit signing
   independently.

If a new authorized session fails, keep the original session open. From the
console restore the saved firewall and service settings, validate them and
reload only the affected service. Recheck a new connection before ending
the recovery session.

## 5. Recover the macOS Tailscale LaunchDaemon

The [launchd wrapper](https://github.com/i9wa4/dotfiles/pull/451) starts
`/bin/sh` and waits for `/nix/store` before launching `tailscaled`.
If launchd reports a missing executable at boot, inspect the installed
plist and mount state.

### 5.1. Diagnose before recovery

Run these on the affected Mac without a manually started `tailscaled`:

```sh
sudo launchctl print system/com.tailscale.tailscaled
pgrep -alf tailscaled
tailscale status
sudo plutil -lint /Library/LaunchDaemons/com.tailscale.tailscaled.plist
sudo plutil -p /Library/LaunchDaemons/com.tailscale.tailscaled.plist
log show --last 1h --style compact \
  --predicate 'process == "launchd" AND eventMessage CONTAINS[c] "tailscaled"'
log show --last 1h --style compact --predicate 'process == "tailscaled"'
```

Save failure times and logs. Registration alone does not prove readiness.
If status requests login, [sign in](#2-sign-in-again). If the CLI cannot
connect, check the mount and plist. A direct store executable means the
wrapper has yet to be activated.

### 5.2. Recover an unavailable daemon

Use a local console. Confirm `/nix/store` is mounted, stop any temporary
foreground daemon and verify the installed plist. If outdated, have the
operator run `nix run '.#switch-darwin'` and recheck before proceeding.

With the current plist installed, unload the system job first:

```sh
sudo launchctl bootout system /Library/LaunchDaemons/com.tailscale.tailscaled.plist
```

Continue only on success or explicit confirmation the job was already
unloaded. Stop on any other error.

```sh
sudo launchctl bootstrap system \
  /Library/LaunchDaemons/com.tailscale.tailscaled.plist &&
  sudo launchctl enable system/com.tailscale.tailscaled &&
  sudo launchctl kickstart -k system/com.tailscale.tailscaled
```

Repeat the [diagnostics](#51-diagnose-before-recovery). Preserve logs on
failure. Confirm the daemon answers the CLI after the next system
activation and reboot.
