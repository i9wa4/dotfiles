# Machine Operations

Operators handle system activation, login and restarts. Agents can apply
Home Manager changes after initial setup. For an existing host, start with
[daily usage](#6-daily-usage) or [Tailscale recovery](tailscale-operations.md).

## 1. Target OS

Use the common steps, then follow [Ubuntu 24.04 LTS](#3-ubuntu) or
[Apple Silicon macOS](#4-macos). Keep a console available. For remote setup,
verify [inbound SSH](tailscale-operations.md#4-verify-openssh-access)
separately.

## 2. Common Setup

### 2.1. GitHub Authentication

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

In a local terminal, run `/usr/bin/ssh-add --apple-use-keychain ~/.ssh/github`
once. For a key without a passphrase use `/usr/bin/ssh-add ~/.ssh/github`.

The signer uses the inherited agent. Only a missing or unreachable socket
triggers a launchd lookup. An empty agent stays selected. Only the login
agent can load the key from Keychain. With the key loaded, compare
`git signing-check` and `env -u SSH_AUTH_SOCK git signing-check` in the
login session. Neither check loads keys.

**Backlog fails but tmux works.** [PanePals][team-launch] runs Codex with
`--no-daemon`. Codex 0.180.0 [clears][child-env] and [filters][stdio-launch] the
environment of stdio MCP servers. Its [Unix defaults][mcp-env] omit
`SSH_AUTH_SOCK`, so
[Backlog](../../../../nix/home-manager/agents/shared/mcp-servers.nix) relies on
the signer's fallback.

[team-launch]: https://github.com/i9wa4/tmux-panepals/blob/v0.28.2/config/panepals.md#L12-L28
[child-env]: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/utils/pty/src/child_command.rs#L96-L104
[stdio-launch]: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/rmcp-client/src/stdio_server_launcher.rs#L479-L487
[mcp-env]: https://github.com/openai/codex/blob/rust-v0.180.0/codex-rs/rmcp-client/src/utils.rs#L163-L175

After a fresh login, test signature creation in a temporary repo. Signer
trust is a separate check.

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

### 2.2. Install Nix and clone dotfiles

Install [multi-user Nix](https://nixos.org/download/). In a new terminal,
check `nix --version`. Add `nix-command flakes` to `experimental-features`
in `~/.config/nix/nix.conf`, preserving existing settings.

```sh
# private-content-scan: allow-next-line
nix run 'nixpkgs#git' -- clone git@github.com:i9wa4/dotfiles ~/ghq/github.com/i9wa4/dotfiles
# private-content-scan: allow-next-line
cd ~/ghq/github.com/i9wa4/dotfiles
```

Home Manager creates `.envrc` with `use flake` if missing. Review its
contents before allowing direnv.

## 3. Ubuntu

1. Use a non-root sudo account. For remote access select **Install OpenSSH
   server** in the installer. Ubuntu manages OpenSSH and its updates.
2. For binary caches, keep existing and approved administrators on one
   `trusted-users` line in `/etc/nix/nix.conf`. After edits run
   `sudo systemctl restart nix-daemon`.
3. Run `nix run '.#switch'` as the user. Then run `nix run '.#switch-ubuntu'`
   locally for [Tailscale](tailscale-operations.md#1-first-setup).
4. Bash already starts zsh. For a zsh login shell over SSH, optionally run
   `sudo chsh -s "$(which zsh)" "$(id -un)"`.

## 4. macOS

Install [Homebrew](https://brew.sh/). Keep the local shell open. From the
checkout, use `macos-p` for personal or `macos-w` for work. Root needs
explicit feature flags on first activation.

```sh
sudo -H nix --extra-experimental-features 'nix-command flakes' \
  run nix-darwin -- switch \
  --flake '.#macos-p' \
  --impure \
  --no-update-lock-file
```

For unmanaged files under `/etc`, see
[recovery](#93-recover-after-macos-update). Then run `nix run '.#switch'` as the
regular user to apply Home Manager. Verify CLI paths in a new login shell before
closing the old one. Register [macSKK dictionaries](#61-macskk-maintenance).
Check that pressing Fn/Globe twice starts Dictation in TextEdit, Chrome and
kitty after login.

## 5. Post Installation

### 5.1. gh (GitHub CLI)

Sign in separately on each machine. Use gh 2.103.0 or newer. Select SSH,
skip uploading the key already registered and complete browser login.

```sh
gh config get expiring_credentials
gh auth login --expiring
gh auth status -h github.com
```

Expect `enabled`. Check account and expiry. Older sessions need a new login.
Revoking the CLI app affects every machine. Never share tokens or device codes.

For Projects, check the caller's account, `GH_CONFIG_DIR` and `project` scope.
Fix overriding `GH_TOKEN` or `GITHUB_TOKEN` at the source. For a saved login
missing the scope, run `gh auth refresh -h github.com -s project` and recheck.

### 5.2. Device setup

Verify
[Tailnet Lock](tailscale-operations.md#3-tailnet-lock-for-three-intended-devices)
before use. Transfer signing authority before retiring a signer.

- [Configuring IAM Identity Center authentication with the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html)
- [Configuration and credential file settings](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-files.html)

Sync browser settings except passwords, addresses and Google Pay. Install the
Okta Browser Plugin and Slack Channels Grouping.

- Google Japanese: `https://www.google.com/search?q=%s`
- Google English:
  `https://www.google.com/search?q=%s&gl=us&hl=en&gws_rd=cr&pws=0`

## 6. Daily Usage

Run from the checkout. Before `switch`,
[save authored Skills](agent-configuration.md#61-choose-a-source). It replaces
manual installs.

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

`switch-darwin` installs the app. Run `nix run '.#macskk'` when you can
restart. It upgrades only macSKK, attempts to restore the pin even on
failure and downloads only missing dictionaries, preserving edits.

- First use: drag the prepared files into the macSKK dictionary list.
- After an upgrade: restart manually and test Japanese input in TextEdit
  and kitty. The command never restarts the Mac.
- Cannot select macSKK: compare TextEdit, Terminal and kitty. Check Secure
  Keyboard Entry and retry at next login without restarting the input method.
- If `l` then `Ctrl-J` inserts a newline in kitty, enable
  **「1文字目を未変換扱い」** in macSKK Compatibility and verify the prompt
  stays on one line. See
  [macSKK #119](https://github.com/mtgto/macSKK/issues/119).

## 7. Scheduled Nix Cleanup

The [one-day expiry](#6-daily-usage) limits rollback even with 30-day cleanup.

- Ubuntu runs `nh clean` weekly with `--keep-since 30d --keep-one`.
  Keep the second Home Manager GC timer off.
- macOS runs nix-darwin GC daily at noon with `--delete-older-than 30d`.
  The Home Manager launchd wrapper passes multiple flags as one argument.

## 8. Expand Ubuntu LVM root

If Ubuntu left a small root volume, inspect the layout before changing it.

```sh
df -hT /
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
findmnt -no SOURCE,FSTYPE /
sudo lvs -o vg_name,lv_path,lv_size
sudo vgs -o vg_name,vg_free_count
```

Stop unless `/` maps to one existing LVM logical volume on ext2, ext3, ext4
or XFS and its volume group has free extents. Confirm the root device from
`findmnt` matches the LV in `lsblk` and `lvs`.

Only if the operator wants **all remaining space** in that group assigned to
`/`, replace `/dev/VG/LV` with the verified root LV path and run
[lvextend](https://man7.org/linux/man-pages/man8/lvextend.8.html).
This also grows the filesystem. It leaves partitions and physical volumes alone.

```sh
sudo lvextend -r -l +100%FREE /dev/VG/LV
df -hT /
lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS
```

## 9. Upgrade Nix

### 9.1. Ubuntu

Upgrade the system profile. `--remove-all` avoids the installer's
`nix-manual` conflict. Check the daemon and socket afterward.

```sh
sudo -i sh -c 'nix-channel --update &&
  nix-env --install --remove-all \
    --attr nixpkgs.nix nixpkgs.cacert &&
  systemctl daemon-reload &&
  systemctl restart nix-daemon'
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

Yank a test line with `yy` in remote Neovim and paste into a Mac app with
Command-V. To send text back, paste in insert mode. Vim users can use tmux
copy mode. The outer terminal must allow OSC 52 writes.

Test in local tmux, then in remote tmux. This overwrites the clipboard.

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
