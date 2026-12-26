# Nix Operations

## 1. Daily Usage

| Command              | Description                                                                                                                                                                                                      |
| -------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `nix run '.#switch'` | Rebuild and activate configuration. After a successful switch, Linux expires Home Manager generations older than 1 day and macOS expires system generations older than 1 day; scheduled cleanup remains separate |
| `nix run '.#update'` | Pin PanePals to the latest published stable release tag, update all flake inputs (including Waza). This changes sources and lock data; it does not activate the machine.                                         |
| `nix flake check`    | Check flake configuration                                                                                                                                                                                        |

**Agents must not run `nix run '.#switch'` (or any other system activation
command) themselves.** On macOS this triggers an interactive `sudo` password
prompt that no automated agent can supply -- both direct execution and the
PanePals `execute-heredoc` approval lane hang or must be cancelled at the
prompt, and the activation never completes. This is not merely a permission
gap to route around; the human running the switch is a durable part of the
workflow. When a task needs the merged changes live on a machine, hand
activation off explicitly (e.g. `BLOCKED: awaiting human to run
nix run '.#switch'` to coordinator, or ask the human directly outside
PanePals) and verify the outcome afterward instead -- do not attempt the
switch, and do not treat a cancelled/hung attempt as something to retry.

One-off host repair helpers are kept as explicit scripts rather than flake
apps. For Ubuntu root LVM expansion, run from the dotfiles repository root:

```sh
sudo bash ./scripts/ubuntu/extend-root-lvm.sh --check
sudo bash ./scripts/ubuntu/extend-root-lvm.sh --apply
```

Use `--apply` only after reviewing the VG/LV target printed by `--check`.

### 1.1. macSKK Maintenance

Both macOS profiles keep macSKK managed by Homebrew and pinned during normal
`nix run '.#switch'`. Activation pins an existing installation before Bundle
can upgrade it; a failed query or pin stops activation. A fresh installation
is pinned by its postinstall action. Other Homebrew packages retain the normal
upgrade policy.

Choose an appropriate time for an intentional macSKK update:

```sh
nix run '.#macskk'
```

This Darwin-only command temporarily unpins and upgrades only macSKK, then
restores the pin even on failure. It reports a re-pin failure clearly. It also
prepares any missing dictionaries in macSKK's sandboxed Dictionaries directory,
even when the app package is already current. Existing files and user edits are
left untouched; missing files are published atomically. Network access to the
two public dictionary repositories is needed only when files are missing.

At first setup, open macSKK settings and drag the prepared dictionary files into
the dictionary list to register them. After an intentional package upgrade,
restart the Mac manually, then verify Japanese input in a native app and kitty.
The command prints the restart reminder before dictionary setup, so it still
appears if a later dictionary fetch fails. It never kills processes, switches
input sources, logs out, or restarts the machine. Run it when a restart is
convenient; routine switches leave the current input session alone.

## 2. Scheduled Nix Cleanup

Cleanup uses the same 30 day retention threshold on Ubuntu and macOS, but
the mechanisms are intentionally different.

- Ubuntu: Home Manager enables `programs.nh.clean` on non-Darwin targets
  with `dates = "weekly"` and `extraArgs = "--keep-since 30d --keep-one"`.
  The standalone Home Manager `nix.gc.automatic` timer stays disabled in
  `nix/flake-parts/modules/ubuntu.nix` to avoid overlapping cleanup timers.
- macOS: nix-darwin owns system cleanup. It runs plain Nix GC daily at noon
  with `--delete-older-than 30d` in `nix/nix-darwin/default.nix`.
- Caveat: macOS is not using scheduled Home Manager `nh clean`. The current
  Home Manager Darwin launchd wrapper passes `extraArgs` as one argument, so
  the space-separated `--keep-since 30d --keep-one` policy is not enabled
  there. Use nix-darwin GC, or add a custom split-argument launchd job if exact
  `nh` parity is required.

## 3. Manual Cache Cleanup

There is no `.#cleanup` flake app. Keep cache deletion as an explicit manual
operation so the operator can review the target paths first.

Low-risk user-owned cache cleanup commands:

```sh
cache_root="${XDG_CACHE_HOME:-$HOME/.cache}"

if command -v uv >/dev/null 2>&1; then
  uv_cache_dir="$(uv cache dir)"
  if command -v pgrep >/dev/null 2>&1 && pgrep -x uv >/dev/null 2>&1; then
    echo "Skipping uv cache prune in $uv_cache_dir (active uv process detected)"
  else
    uv cache prune
  fi
fi

rm -rf "$cache_root/pre-commit" "$cache_root/ruff" "$HOME/.npm"
```

Linux-only additions:

```sh
cache_root="${XDG_CACHE_HOME:-$HOME/.cache}"
rm -rf "$cache_root/go-build" "$cache_root/nix"
```

macOS-only additions:

```sh
rm -rf "$HOME/Library/Caches/pre-commit" "$HOME/Library/Caches/ruff"
```

## 4. Upgrade Nix

Nix upgrade ownership differs by OS. On macOS, `nix-darwin` manages
`nix-daemon` declaratively, so the daily `update` + `switch` flow covers
upgrades. On Ubuntu, the system `nix-daemon` is outside home-manager's scope,
so upgrade it separately from the root Nix profile.

### 4.1. Ubuntu

For a normal upgrade, do not re-run the curl installer. Upgrade the system Nix
profile as root, then reload and restart `nix-daemon`. `--remove-all` avoids a
profile conflict with the `nix-manual` output from the original installer:

```sh
sudo -i sh -c 'nix-channel --update &&
  nix-env --install --remove-all \
    --attr nixpkgs.nix nixpkgs.cacert &&
  systemctl daemon-reload &&
  systemctl restart nix-daemon'
```

Verify:

```sh
nix --version
systemctl is-active nix-daemon.service nix-daemon.socket
```

### 4.2. macOS

Part of the daily flow. `nix-darwin` rewrites
`/Library/LaunchDaemons/org.nixos.nix-daemon.plist` and reloads the daemon
whenever `pkgs.nix` resolves to a new store path.

```sh
nix run '.#update'    # Bump flake.lock (nixpkgs → new Nix)
nix run '.#switch'    # Rebuild; nix-darwin reloads nix-daemon
```

Do NOT re-run the curl installer on macOS. The next `nix run '.#switch'`
reverts the daemon plist to what `nixpkgs` pins, effectively undoing (or even
downgrading) any version the installer put in place.

Verify:

```sh
nix --version
```

### 4.3. Recover After macOS Update

macOS updates can break nix-darwin in two ways:

- Replace `/etc/zshrc` and `/etc/zshenv` symlinks with Apple defaults
- Corrupt files in the Nix store (APFS volume at `/nix`), leaving them empty

1. Source Nix manually (if `nix` is not found)

   ```sh
   . '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh'
   ```

1. Rename conflicting `/etc` files

   ```sh
   sudo mv /etc/bashrc /etc/bashrc.before-nix-darwin 2>/dev/null || true
   sudo mv /etc/zshrc /etc/zshrc.before-nix-darwin 2>/dev/null || true
   sudo mv /etc/zshenv /etc/zshenv.before-nix-darwin 2>/dev/null || true
   sudo mv /etc/zprofile /etc/zprofile.before-nix-darwin 2>/dev/null || true
   ```

1. Repair corrupted store paths

   ```sh
   sudo nix-store --verify --check-contents --repair
   ```

1. Re-run darwin-rebuild

   ```sh
   sudo -i /nix/var/nix/profiles/system/sw/bin/darwin-rebuild switch \
     --flake '.#macos-p' --impure
   ```

1. Open a new terminal

cf. <https://github.com/nix-darwin/nix-darwin/issues/149>

## 5. Recover the macOS Tailscale LaunchDaemon

nix-darwin manages `/Library/LaunchDaemons/com.tailscale.tailscaled.plist`.
It reloads changed definitions. The switch app also recovers an unloaded job
and starts a stopped daemon without killing a running one.

At one boot, launchd reported `Missing executable` for the
Nix-store `tailscaled` path before the service became available. The plist now
starts `/bin/sh`, waits for `/nix/store` with `/bin/wait4path`, then executes
`tailscaled` ([PR #451](https://github.com/i9wa4/dotfiles/pull/451)). The
boot-time mount ordering is the likely cause of that observation; a successful
switch and reboot with the new plist have not yet been verified.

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

Record the time of the failed `switch` or reboot alongside the launchd output
and logs. `launchctl print` proves that the job is registered, not that the
daemon has finished waiting, is running, or answers the CLI. A login-required
response from `tailscale status` differs from `failed to connect to local
Tailscale service`; investigate authentication separately if the daemon is
responsive. If the installed plist still starts a Nix-store executable
directly, the merged fix has not been activated on this Mac.

### 5.2. Recover an unavailable daemon

First confirm `/nix/store` is mounted and stop any foreground `sudo tailscaled`
used as a temporary workaround. Run recovery locally: restarting the job can
briefly disconnect a remote Tailscale session. If the installed plist is old,
have the operator run `nix run '.#switch'` to install the current version;
agents must not run system activation themselves (section 1).

With the current plist installed, unload the system job first:

```sh
sudo launchctl bootout system /Library/LaunchDaemons/com.tailscale.tailscaled.plist
```

Continue only if `bootout` succeeded or launchctl explicitly reports that the
job was already not loaded. Stop and inspect any other error; do not run the
following commands after an unexpected failure. Then bootstrap, enable, and
start the job in order. The `&&` chain stops at the first failed command:

```sh
sudo launchctl bootstrap system \
  /Library/LaunchDaemons/com.tailscale.tailscaled.plist &&
  sudo launchctl enable system/com.tailscale.tailscaled &&
  sudo launchctl kickstart -k system/com.tailscale.tailscaled
```

Repeat the checks in section 5.1. Confirm that `tailscaled` is running and
`tailscale status` can contact it. If it still cannot, preserve the launchd
and daemon logs before trying another reload. Verify the same checks after
the next successful `switch` and after reboot; manual reloading alone does
not close [#422](https://github.com/i9wa4/dotfiles/issues/422).
