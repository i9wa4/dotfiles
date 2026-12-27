# Machine Operations

Operators handle system activation, login and restarts. Agents can apply
Home Manager changes after initial setup. For an existing host, start with
[daily usage](#6-daily-usage) or [Tailscale recovery](tailscale-operations.md).

## 1. Target OS

- macOS (Apple Silicon)
- Ubuntu 24.04 LTS

## 2. Common Setup

### 2.1. GitHub Authentication

For a remote setup, first verify
[host access over Tailscale](tailscale-operations.md#4-verify-openssh-access).
Keep console access available for initial provisioning. GitHub authentication
and inbound host access have separate keys and policies.

Use `~/.ssh/github` if available. Only for a new key, run
`ssh-keygen -t ed25519 -f ~/.ssh/github`. Register the **public** key
`~/.ssh/github.pub` twice in
[GitHub SSH settings](https://github.com/settings/keys), once for authentication
and once for signing.

Merge any missing settings into `~/.ssh/config`. Test with `ssh -T github.com`.

```sshconfig
Host github.com
  IdentityFile ~/.ssh/github
  User git
```

#### 2.1.1. macOS commit signing

Once, in a local terminal, add the same key to the login agent and save
its passphrase in Keychain. Approve the macOS prompt if requested.

```sh
/usr/bin/ssh-add --apple-use-keychain ~/.ssh/github
```

For a key without a passphrase, use `/usr/bin/ssh-add ~/.ssh/github`.
Git uses the inherited SSH agent. If its socket is missing or unreachable,
the macOS signer asks launchd for the login agent. An empty agent stays
selected. Only the login agent can load this key from Keychain.
`git signing-check` checks availability without loading a key.

A commit from Backlog can fail even when signing works in the same tmux
pane. [PanePals v0.28.2][team-launch] starts Codex with `--no-daemon`.
Codex 0.180.0 [clears the child environment][child-env] and
[passes selected variables][stdio-launch] to local stdio MCP servers.
Its [Unix defaults][mcp-env] omit `SSH_AUTH_SOCK`. Our
[Backlog configuration](../../../../nix/home-manager/agents/shared/mcp-servers.nix)
runs `backlog mcp start --cwd ~/backlog` without adding it.

The signer looks up the login socket for its own process so callers need
no MCP-specific configuration. With the key already loaded, run
`env -u SSH_AUTH_SOCK git signing-check` to check this fallback from a
terminal. This requires access to the macOS login session.

[team-launch]: https://github.com/i9wa4/tmux-panepals/blob/v0.28.2/config/panepals.md#L12-L28
[child-env]: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/utils/pty/src/child_command.rs#L96-L104
[stdio-launch]: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/rmcp-client/src/stdio_server_launcher.rs#L479-L487
[mcp-env]: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/rmcp-client/src/utils.rs#L163-L175

After a fresh login, run this in a local terminal. The test creates an
unreferenced signed commit in a temporary repository and removes it on success.

```sh
/usr/bin/ssh-keygen -lf ~/.ssh/github.pub
(
  set -eu
  tmp=$(mktemp -d)
  git init -q "$tmp"
  cd "$tmp"
  git commit --allow-empty -S -m 'Signing check'
  git signing-check
  git cat-file commit HEAD | grep '^gpgsig -----BEGIN SSH SIGNATURE-----'
  cd ..
  rm -rf "$tmp"
)
```

This checks signature creation. Git's allowed signers file separately
controls which signatures you trust.

### 2.2. Install Nix

Follow the [multi-user installer](https://nixos.org/download/).
Open a new terminal and verify with `nix --version`.

### 2.3. Enable Nix Flakes

In `~/.config/nix/nix.conf`, include `nix-command flakes` in
`experimental-features`. Preserve any other features and settings.

### 2.4. Clone dotfiles

```sh
# private-content-scan: allow-next-line
nix run 'nixpkgs#git' -- clone git@github.com:i9wa4/dotfiles ~/ghq/github.com/i9wa4/dotfiles
```

```sh
# private-content-scan: allow-next-line
cd ~/ghq/github.com/i9wa4/dotfiles
```

Home Manager creates `.envrc` with `use flake` if missing. Review its
contents before allowing direnv.

## 3. Ubuntu

Select **Install OpenSSH server** during Ubuntu Server setup when remote
access is required. Ubuntu owns the service, socket and security updates.
Check `apt policy openssh-server` and the system update status. Home Manager
does not install a second daemon or start a login agent for the caller.

### 3.1. Operator account

Use a non-root account with sudo access for system setup. Run Home Manager
as that user.

### 3.2. Configure /etc/nix/nix.conf

Review `/etc/nix/nix.conf` with the operator. For the configured binary
caches, keep authorized Nix users together on one `trusted-users` line.
Preserve existing trusted entries. Only grant this access to trusted
administrators. Restart with `sudo systemctl restart nix-daemon` after edits.

### 3.3. Expand Ubuntu LVM Root If Needed

Ubuntu's installer can leave `/` as a 100G logical volume even when the disk
and LVM physical volume are much larger. From the dotfiles repository root,
check this before regular use:

```sh
tools=$(nix build '.#go-tools' --no-link --print-out-paths)
sudo "$tools/bin/extend-root-lvm" --check
```

If the check reports free VG extents for the root logical volume, review the
reported VG/LV target and extend `/` with the managed helper:

```sh
sudo "$tools/bin/extend-root-lvm" --apply
```

The helper only handles the common case where `/` is already on LVM and the VG
has free extents. It does not resize disk partitions or physical volumes.

### 3.4. Initial home-manager switch

```sh
nix run '.#switch'
```

Have the operator run `nix run '.#switch-ubuntu'` locally to install the
Tailscale unit. See [first sign-in](tailscale-operations.md#1-first-setup).

### 3.5. Set zsh as default shell (optional)

`~/.bashrc` auto-switches to zsh, but setting the login shell
is useful for regular SSH connections:

```sh
sudo chsh -s $(which zsh) $(id -un)
```

## 4. macOS

### 4.1. Check shell files

If nix-darwin reports an unmanaged file under `/etc`, inspect the named
file and preserve its contents before moving it aside. See
[macOS recovery](#93-recover-after-macos-update).

### 4.2. Install Homebrew

Install [Homebrew](https://brew.sh/) first. nix-darwin manages its packages.

### 4.3. Initial darwin-rebuild

Keep a local shell open. Run from the checkout as the intended user.
Use `macos-p` for a personal Mac or replace it with `macos-w` for work.
Root needs the feature flags on the first run.

```sh
sudo -H nix --extra-experimental-features 'nix-command flakes' \
  run nix-darwin -- switch \
  --flake '.#macos-p' \
  --impure \
  --no-update-lock-file
```

Then run `nix run '.#switch'` as the regular user to apply Home Manager.
Verify CLI paths in a new login shell before closing the old one.
Register [macSKK dictionaries](#61-macskk-maintenance). Check that pressing
Fn/Globe twice starts Dictation in TextEdit, Chrome and kitty after login.

## 5. Post Installation

### 5.1. gh (GitHub CLI)

Sign in separately on each machine. Use gh 2.103.0 or newer. Select SSH,
skip uploading the key already registered and complete browser login.

```sh
gh config get expiring_credentials
gh auth login --expiring
gh auth status -h github.com
```

Expect `enabled` after Home Manager activation. Verify the active account
and expiry. Older sessions need a fresh login to opt in. Revoking the
GitHub CLI app on GitHub affects all machines.

For GitHub Projects, check the account and `project` scope in the same
shell, OS account and `GH_CONFIG_DIR` as the caller. `GH_TOKEN` and
`GITHUB_TOKEN` take precedence over saved credentials. Update those at
the source. Only for a saved login missing the scope, run
`gh auth refresh -h github.com -s project` and check status again.

Fetch tokens at runtime with `gh auth token`. Never log, share or copy
tokens or device codes between machines.

### 5.2. Tailnet Lock

Before using a new device, verify
[Tailnet Lock](tailscale-operations.md#3-tailnet-lock-for-three-intended-devices).
Transfer signing authority before retiring a signer. Never reinitialize the lock
to replace a device.

### 5.3. AWS CLI

- [Configuring IAM Identity Center authentication with the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html)
- [Configuration and credential file settings](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-files.html)

### 5.4. Web Browser

Sync settings except passwords, addresses and Google Pay. Install the
Okta Browser Plugin and Slack Channels Grouping.

- Google Japanese: `https://www.google.com/search?q=%s`
- Google English:
  `https://www.google.com/search?q=%s&gl=us&hl=en&gws_rd=cr&pws=0`

## 6. Daily Usage

Run from the checkout. For a user-only edit, use `nix run '.#switch'`. It
replaces manually installed Skills.
[Save authored files first](agent-configuration.md#61-choose-a-source). After
setup, agents may apply user changes. The operator handles first setup, system
changes, login and restarts.

| Command                     | Effect                                                                                                                     |
| --------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| `nix run '.#update'`        | Refresh flake inputs using gh. Review `flake.lock` before activation.                                                      |
| `nix run '.#switch'`        | Apply Home Manager on either OS without sudo or a host prompt. Leave tailscaled running.                                   |
| `nix run '.#switch-darwin'` | Apply nix-darwin, Homebrew and tailscaled. Reuse the host name or ask for a profile. Append `-- --select` to choose again. |
| `nix run '.#switch-ubuntu'` | Manage tailscaled. A changed unit or store path can restart it and interrupt SSH.                                          |
| `nix run '.#apt-upgrade'`   | Update Ubuntu packages separately with sudo.                                                                               |
| `nix run '.#macskk'`        | Maintain macSKK and dictionaries on macOS. See [macSKK](#61-macskk-maintenance).                                           |
| `nix flake check`           | Run checks without activation.                                                                                             |

`switch` expires user generations older than one day. `switch-darwin`
does the same for system generations. Neither waits for scheduled cleanup.

Keep local access available before system changes. On macOS, check the user
build with
`nix build '.#homeConfigurations.macos.activationPackage' --impure --no-link`.
If both layers changed, run `switch-darwin` before `switch` and verify a new
login. On Ubuntu, run `switch-ubuntu` after Tailscale updates.

Both Mac profiles pin Chrome and macSKK during `switch-darwin`.
Check the Homebrew pin after activation and use
`chrome://settings/help` to check for updates in Chrome.

### 6.1. macSKK Maintenance

`switch-darwin` installs macSKK without fetching dictionaries. To update the
package or prepare missing dictionaries, run this when you can restart:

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

If macSKK is listed but cannot be selected, compare TextEdit with kitty
and Terminal. Record Secure Keyboard Entry status and whether selection
recovers at the next login. Avoid restarting the input method mid-session.

If `l` then `Ctrl-J` returns to hiragana but inserts a newline in kitty,
enable **「1文字目を未変換扱い」** in macSKK Compatibility. Verify the
prompt stays on one line. This worked with macSKK 2.21.0 and kitty 0.49.2,
even though **「空文字挿入」** and discarding Ctrl-J in kitty did not help.
The failure reproduced with `kitty --config NONE` and a line feed in
`--debug-input`. See [macSKK #119](https://github.com/mtgto/macSKK/issues/119),
[#362](https://github.com/mtgto/macSKK/pull/362) and
[#364](https://github.com/mtgto/macSKK/pull/364).

## 7. Scheduled Nix Cleanup

The one-day generation expiry in [daily usage](#6-daily-usage) runs
independently of scheduled cleanup. A 30-day cleanup threshold does
not guarantee 30 days of rollback history.

- Ubuntu runs `nh clean` weekly with `--keep-since 30d --keep-one`.
  Keep the second Home Manager GC timer off.
- macOS runs nix-darwin GC daily at noon with `--delete-older-than 30d`.
  The Home Manager launchd wrapper passes multiple flags as one argument.

## 8. Manual Cache Cleanup

Check disk usage before removing any cache. Use the affected tool's own
cleanup command and preserve credentials, project data and active builds.

## 9. Upgrade Nix

### 9.1. Ubuntu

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

### 9.2. macOS

Run `nix run '.#update'`, review the lockfile, then have the operator run
`nix run '.#switch-darwin'`. Check `nix --version` in a new shell.
nix-darwin manages the daemon, so skip the standalone installer.

### 9.3. Recover After macOS Update

1. If Nix is missing from PATH, source
   `/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh`.
2. If
   [shell files conflict](https://github.com/nix-darwin/nix-darwin/issues/149),
   review each reported file. Back up only conflicting regular files under a
   fresh name ending in `.before-nix-darwin`. Preserve existing backups. Leave
   `/etc/resolver/ts.net` to Tailscale.
3. For suspected store corruption, have the operator review the failure
   before running `sudo nix-store --verify --check-contents --repair`.
4. From the checkout, rerun `nix run '.#switch-darwin' -- --select` with
   the correct profile. Verify in a new terminal before closing this one.

## 10. Clipboard from Ubuntu to a Mac

In Neovim inside the remote tmux session, yank a distinctive line with
`yy`. Paste into a local Mac app with Command-V to verify the entire path.
For the reverse direction, use the Mac terminal's paste action in insert
mode. A remote tmux buffer can contain different text from the Mac clipboard.

- `config/nvim/nvim/init.lua` sets `unnamedplus` and selects the tmux
  clipboard provider on both hosts. Ordinary yanks use the `+` register.
- `config/vim/vimrc` keeps Vim's default registers. Use tmux copy mode
  when Vim has no clipboard provider.
- `config/tmux/tmux.conf` enables `set-clipboard` and `allow-passthrough`.
  Remote tmux sends clipboard writes over SSH through local tmux. The
  outer Mac terminal must accept OSC 52 writes.

### 10.1. Troubleshooting

Use harmless test text. The following checks can replace the clipboard.
Start in local macOS tmux, then repeat in remote Ubuntu tmux.

```sh
tmux show-options -s set-clipboard
tmux show-options -p -A allow-passthrough
printf 'clipboard test from %s' "$(hostname)" | tmux load-buffer -w -
tmux save-buffer -
```

Both options should be `on`. After each test, compare the tmux buffer
with what pastes into a Mac app.

- If local tmux has the text but the Mac does not, check the terminal's
  OSC 52 permission and tmux terminal capabilities.
- If only the remote test fails, check both tmux layers and whether the
  local SSH pane accepts the remote clipboard sequence.
- If both tests work, yank again in Neovim and inspect `:set clipboard?`,
  `:reg +` and `:checkhealth vim.provider`. Check `tmux save-buffer -`
  in that session to see whether the yank reached tmux.

To resend the current tmux buffer, run
`tmux save-buffer - | tmux load-buffer -w -`.
