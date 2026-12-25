# shellcheck shell=bash
# Invoked by Git through pkgs.writeShellScript (Bash).
set -eu

key="$HOME/.ssh/github.pub"
if [[ ${1:-} == --check ]]; then
  if [[ $(git config --path --get user.signingkey) != "$key" ]]; then
    echo 'Expected user.signingkey to point to ~/.ssh/github.pub. Check Git overrides.' >&2
    exit 1
  fi
else
  # Leave verification and other signing identities alone.
  signing_key() {
    while (($# > 1)); do
      if [[ $1 == -f ]]; then
        printf '%s' "$2"
        return
      fi
      shift
    done
  }
  if [[ ${1:-} != -Y || ${2:-} != sign || $(signing_key "$@") != "$key" ]]; then
    exec /usr/bin/ssh-keygen "$@"
  fi
fi

unavailable() {
  echo 'Login SSH agent unavailable. Sign in locally again and run git signing-check.' >&2
  exit 2
}

# Restored panes can inherit a socket from a previous login.
SSH_AUTH_SOCK=$(/bin/launchctl getenv SSH_AUTH_SOCK) || unavailable
export SSH_AUTH_SOCK
[[ -S $SSH_AUTH_SOCK ]] || unavailable

if ! info=$(/usr/bin/ssh-keygen -E sha256 -lf "$key" 2>/dev/null); then
  echo 'Check that ~/.ssh/github.pub contains the signing public key.' >&2
  exit 1
fi
read -r _ fingerprint _ <<<"$info"
identities=$(/usr/bin/ssh-add -l -E sha256 2>/dev/null) || {
  [[ $? == 1 ]] || unavailable
  identities=
}
if ! /usr/bin/awk -v fp="$fingerprint" '$2 == fp { found=1 } END { exit !found }' <<<"$identities"; then
  if [[ $1 == --check ]] || ! /usr/bin/ssh-add -q --apple-use-keychain "$HOME/.ssh/github" </dev/null; then
    echo 'Signing key missing. Run /usr/bin/ssh-add --apple-use-keychain ~/.ssh/github locally.' >&2
    exit 1
  fi
fi

if [[ $1 == --check ]]; then
  echo "Signing identity ready: $fingerprint"
  exit 0
fi
exec /usr/bin/ssh-keygen "$@"
