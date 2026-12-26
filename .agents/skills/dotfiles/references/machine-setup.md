# Machine Setup

## 1. Target OS

- macOS (Apple Silicon)
- Ubuntu 24.04 LTS

## 2. Common Setup

### 2.1. GitHub Authentication

For a remote setup, first verify
[host access over Tailscale](tailscale-operations.md#4-verify-openssh-access).
Keep console access available for initial provisioning. GitHub authentication
and inbound host access have separate keys and policies.

1. Reuse your existing key. Only generate a key if you need a new one

   ```sh
   ssh-keygen -t ed25519 -f ~/.ssh/github
   ```

1. Copy public key

   ```sh
   cat ~/.ssh/github.pub
   ```

1. Add SSH key to GitHub
   - Go to <https://github.com/settings/keys>
   - Click "New SSH key"
   - Title: any name (e.g., PC name)
   - Key type: Authentication Key
   - Paste the public key

1. Add Signing key to GitHub
   - Click "New SSH key" again
   - Title: any name
   - Key type: Signing Key
   - Paste the same public key

1. Configure SSH (skip this block if the host is already configured)

   ```sh
   cat >> ~/.ssh/config << 'EOF'
   Host github.com
   	IdentityFile ~/.ssh/github
   	User git
   EOF
   ```

1. Verify connection

   ```sh
   ssh -T github.com
   ```

#### 2.1.1. macOS commit signing

Once, in a local terminal, add the same key to the login agent and save
its passphrase in Keychain. Approve the macOS prompt if requested.

```sh
/usr/bin/ssh-add --apple-use-keychain ~/.ssh/github
```

For a key without a passphrase, use `/usr/bin/ssh-add ~/.ssh/github`.
Git uses the shell's SSH agent. On macOS, signing can load this key
from Keychain into the default launchd agent. `git signing-check` only
checks availability. An empty agent before the first signature is normal.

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

```sh
sh <(curl --proto '=https' --tlsv1.2 -L https://nixos.org/nix/install) --daemon
```

or

```sh
curl --proto '=https' --tlsv1.2 -L https://nixos.org/nix/install | sh -s -- --daemon
```

Open a new terminal to verify:

```sh
nix --version
```

cf. <https://nixos.org/download/#nix-install-linux>

### 2.3. Enable Nix Flakes

```sh
mkdir -p ~/.config/nix
```

```sh
echo "experimental-features = nix-command flakes" > ~/.config/nix/nix.conf
```

### 2.4. Clone dotfiles

```sh
# private-content-scan: allow-next-line
nix run nixpkgs#git -- clone git@github.com:i9wa4/dotfiles ~/ghq/github.com/i9wa4/dotfiles
```

```sh
# private-content-scan: allow-next-line
cd ~/ghq/github.com/i9wa4/dotfiles
```

### 2.5. Create .envrc for direnv

```sh
echo "use flake" > .envrc
```

## 3. Ubuntu

Select **Install OpenSSH server** during Ubuntu Server setup when remote
access is required. Ubuntu owns the service, socket and security updates.
Check `apt policy openssh-server` and the system update status. Home Manager
does not install a second daemon or start a login agent for the caller.

### 3.1. Create a User with sudo Privileges

```sh
sudo adduser <username>
```

```sh
sudo usermod -aG sudo <username>
```

To delete a user and their home directory:

```sh
sudo deluser --remove-home <username>
```

### 3.2. Configure /etc/nix/nix.conf

`/etc/nix/nix.conf` is a real file (not managed by Nix). Configure it manually
with `sudo`.

Add the current user to `trusted-users` so that binary caches (e.g.,
`cache.numtide.com`) work. Without this, caches are silently ignored and
packages are compiled from source.

```sh
cat /etc/nix/nix.conf
```

Ensure there is exactly one `trusted-users` line that includes your username:

```sh
sudo vim /etc/nix/nix.conf
```

Example:

```ini
# Bad: last line wins, earlier entries are ignored
trusted-users = root userA
trusted-users = root userB

# Good: all users in one line
trusted-users = root userA userB
```

Also consider setting `max-jobs = auto` to use all available CPU cores for
builds (default is 1):

```ini
max-jobs = auto
```

Restart nix-daemon to apply:

```sh
sudo systemctl restart nix-daemon
```

### 3.3. Expand Ubuntu LVM Root If Needed

Ubuntu's installer can leave `/` as a 100G logical volume even when the disk
and LVM physical volume are much larger. From the dotfiles repository root,
check this before regular use:

```sh
sudo bash ./scripts/ubuntu/extend-root-lvm.sh --check
```

If the check reports free VG extents for the root logical volume, review the
reported VG/LV target and extend `/` with the managed helper:

```sh
sudo bash ./scripts/ubuntu/extend-root-lvm.sh --apply
```

The helper only handles the common case where `/` is already on LVM and the VG
has free extents. It does not resize disk partitions or physical volumes.

### 3.4. Initial home-manager switch

```sh
nix run home-manager -- switch --flake '.#ubuntu' --impure -b backup
```

### 3.5. Set zsh as default shell (optional)

`~/.bashrc` auto-switches to zsh, but setting the login shell
is useful for regular SSH connections:

```sh
sudo chsh -s $(which zsh) $(id -un)
```

## 4. macOS

### 4.1. Backup Shell Configs

nix-darwin will fail if /etc/zshenv or /etc/zshrc exist
with unrecognized content.

```sh
sudo mv /etc/bashrc /etc/bashrc.before-nix-darwin 2>/dev/null || true
```

```sh
sudo mv /etc/zshrc /etc/zshrc.before-nix-darwin 2>/dev/null || true
```

cf. <https://github.com/nix-darwin/nix-darwin/issues/149>

### 4.2. Install Homebrew

nix-darwin manages Homebrew packages,
but Homebrew itself must be installed manually.

```sh
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

cf. <https://brew.sh/>

### 4.3. Initial darwin-rebuild

Section 2.3 enables `nix-command` and `flakes` for your user. The first
macOS activation runs Nix as root, before nix-darwin has installed its
system-wide Nix settings, so enable both features on this invocation.
`sudo -H` sets HOME to root's home and avoids the mismatched-HOME warning;
the target macOS user is still selected from `SUDO_USER`.

Personal Mac:

```sh
sudo -H nix --extra-experimental-features 'nix-command flakes' \
  run nix-darwin -- switch \
  --flake '.#macos-p' \
  --impure \
  --no-update-lock-file
```

Work Mac:

```sh
sudo -H nix --extra-experimental-features 'nix-command flakes' \
  run nix-darwin -- switch \
  --flake '.#macos-w' \
  --impure \
  --no-update-lock-file
```

After a successful activation, nix-darwin manages the system-wide
`nix-command flakes` settings. Open a new terminal after completion. On macOS,
the switch installs and pins macSKK without fetching dictionaries. When ready
to restart after any macSKK package update, run `nix run '.#macskk'` from this
repository. This prepares missing dictionaries without replacing existing ones.
At first setup, drag the prepared files from macSKK's sandboxed Documents/
Dictionaries directory into the dictionary list in macSKK settings. Restart
the Mac manually after an update, then verify Japanese input in a native app
and kitty. See [Nix Operations](nix-operations.md#11-macskk-maintenance).

## 5. Post Installation

### 5.1. gh (GitHub CLI)

有効期限付きで自動更新される OAuth 認証には gh 2.103.0 以降が必要です。 Home
Manager は `expiring_credentials = "enabled"` を設定します。設定の反映後は
`gh config get expiring_credentials` が `enabled` を返すことを確認してください。
初回のログインでは `--expiring` を明示します。Home Manager
の設定が反映された後は、
将来のログインで毎回このフラグを指定する必要はありません。

各マシンで個別に認証します。既存の認証は自動で移行されないため、必要なら
`gh auth logout -h github.com`
で古いセッションを終了してから再認証してください。このコマンドは当該マシンの
認証情報だけを削除し、GitHub 側の OAuth アプリの許可は取り消しません。

```sh
gh auth login --expiring
# Git の操作プロトコルに SSH を選ぶ
# SSH 公開鍵のアップロードをスキップする
# Web ブラウザーでログインする
gh auth status
```

`gh auth status` で認証状態と有効期限を確認します。GitHub の設定で GitHub CLI
アプリの許可を取り消すと、全マシンの CLI 認証が無効になります。許可を取り消す
場合は新しいログインの前に行い、その後すべてのマシンで再認証してください。
不要な PAT は GitHub の設定で個別に取り消します。Git の SSH 運用はそのままです。

GitHub Projects を操作するときは、対象の操作と同じ OS ユーザー、同じ GitHub CLI
の設定ディレクトリ、同じ `GH_TOKEN` / `GITHUB_TOKEN` の設定で、
アクティブなアカウントと `project`
スコープの有無を確認します。設定ディレクトリは `GH_CONFIG_DIR`
を優先し、未設定なら `XDG_CONFIG_HOME/gh`、両方未設定なら `$HOME/.config/gh`
です。確認時と更新時に同じ設定を使います。
対象のアカウントがアクティブでない場合は、その認証環境を確認してから進めてください。

```sh
gh auth status -h github.com
```

`GH_TOKEN` または `GITHUB_TOKEN` が設定されている場合は、そのトークンが
保存済み認証より優先されます。`project` スコープが不足していれば、トークンの
発行元で権限を変更するか、環境変数のトークンを使わない保存済み認証に切り替え、
同じコマンドで再確認してください。`gh auth refresh` では環境変数のトークンを
更新できません。

保存済み認証を使い、アクティブなアカウントに `project` スコープがない場合だけ、
次を実行します。すでにある場合は認証を更新する必要はありません。

```sh
gh auth refresh -h github.com -s project
gh auth status -h github.com
```

更新後は同じアカウントに `project` スコープが付与されたことを確認します。
トークンやデバイスコードは文書・ログ・スクリーンショットに記録せず、共有しないでください。

別のマシンへ認証トークンをコピーせず、そのマシンでも上記のログインを実行します。
スクリプトが GitHub API のトークンを必要とする場合は、実行のたびに
`gh auth token` から取得し、古い値を保存して再利用しないでください。 `GH_TOKEN`
や `gh auth login --with-token` で手動指定するトークンは別の認証経路であり、
この自動更新の対象ではありません。

### 5.2. Tailnet Lock の確認（必須）

新しい端末を利用可能と判断する前に、CLI が使える場合は
`tailscale lock status`、それ以外は対応するクライアント画面と管理画面の
**Machines** で Tailnet Lock の状態を確認します。**Locked out**
なら、既に信頼された署名担当による端末鍵への署名を人間が承認し、許可された
相手との通信を確認してください。事前確認、承認、結果検証の手順は
[Tailscale Operations の運用手順](tailscale-operations.md#3-tailnet-lock-for-three-intended-devices)
に従います。

この端末が署名担当を交換する場合は、**旧端末の消去・売却・廃止より前に**
署名権限を移行します。最後の信頼済み CLI 対応の署名担当を移行完了前に
消去してはいけません。交換先と署名担当の状態を確認し、旧端末の削除には
別途人間の承認を得て、利用予定の3台に戻します。端末交換を理由に
`tailscale lock init` を再実行してはいけません。

### 5.3. AWS CLI

- [Configuring IAM Identity Center authentication with the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-sso.html)
- [Configuration and credential file settings](https://docs.aws.amazon.com/cli/latest/userguide/cli-configure-files.html)

### 5.4. Web Browser

#### 5.4.1. Setting Synchronization

- Password: No
- Address: No
- Google Pay: No
- The Others: Yes

#### 5.4.2. Search Engine

- Google Japanese: `https://www.google.com/search?q=%s`
- Google English:
  `https://www.google.com/search?q=%s&gl=us&hl=en&gws_rd=cr&pws=0`

#### 5.4.3. Extensions

- Okta Browser Plugin
- Slack Channels Grouping
