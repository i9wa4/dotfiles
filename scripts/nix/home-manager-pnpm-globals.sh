#!/usr/bin/env bash
set -euo pipefail

# Exit-code contract with nix/home-manager/modules/pnpm.nix:
#   exit 3 = a security guard binary (safe-chain / aikido-pnpm) is missing, so
#            activation MUST fail. Only the guard checks below (each sets
#            guard_missing=1 first) may exit 3.
#   any other non-zero status (registry/network errors, ...) is only a warning.
# A child command (pnpm, node, jq, safe-chain) can exit 3 on its own, so the
# EXIT trap turns every 3 that did not come from a guard into 1.
guard_missing=0
normalize_exit_status() {
  local status=$?
  if [ "$status" -eq 3 ] && [ "$guard_missing" -ne 1 ]; then
    exit 1
  fi
}
trap normalize_exit_status EXIT

: "${DOTFILES_HOME_DIR:?DOTFILES_HOME_DIR is required}"
: "${DOTFILES_JQ:?DOTFILES_JQ is required}"
: "${DOTFILES_NODE:?DOTFILES_NODE is required}"
: "${DOTFILES_PNPM:?DOTFILES_PNPM is required}"
: "${DOTFILES_PNPM_MINIMUM_RELEASE_AGE_HOURS:?DOTFILES_PNPM_MINIMUM_RELEASE_AGE_HOURS is required}"
: "${DOTFILES_PNPM_MINIMUM_RELEASE_AGE_MINUTES:?DOTFILES_PNPM_MINIMUM_RELEASE_AGE_MINUTES is required}"

home_dir=$DOTFILES_HOME_DIR
jq_bin=$DOTFILES_JQ
node=$DOTFILES_NODE
pnpm=$DOTFILES_PNPM
pnpm_minimum_release_age_hours=$DOTFILES_PNPM_MINIMUM_RELEASE_AGE_HOURS
pnpm_minimum_release_age_minutes=$DOTFILES_PNPM_MINIMUM_RELEASE_AGE_MINUTES

pnpm_config_home="${home_dir}/.config"
pnpm_home="${home_dir}/.local/share/pnpm"
pnpm_bin="${home_dir}/.local/bin"
pnpm_global_dir="${pnpm_home}/global"
pnpm_store_dir="${pnpm_home}/store"
legacy_npm_prefix="${home_dir}/.local"

echo "Cleaning node package-manager caches..."
rm -rf "${home_dir}/.npm" "${home_dir}/.cache/pnpm"

mkdir -p "$pnpm_bin" "$pnpm_global_dir" "$pnpm_store_dir" "${pnpm_config_home}/pnpm"
export XDG_CONFIG_HOME="$pnpm_config_home"
export PNPM_HOME="$pnpm_home"
export PATH="${pnpm_bin}:${pnpm%/pnpm}:${node%/node}:$PATH"

"$pnpm" config set --location=global globalBinDir "$pnpm_bin" >/dev/null
"$pnpm" config set --location=global globalDir "$pnpm_global_dir" >/dev/null
"$pnpm" config set --location=global storeDir "$pnpm_store_dir" >/dev/null
"$pnpm" config set --location=global minimumReleaseAge "$pnpm_minimum_release_age_minutes" >/dev/null

pnpm_package_installed() {
  # shellcheck disable=SC2016 # jq receives $pkg via --arg.
  "$pnpm" list -g --depth=0 --json 2>/dev/null |
    "$jq_bin" -e --arg pkg "$1" '
      if type == "array" then
        (.[0].dependencies // {})
      else
        (.dependencies // {})
      end | has($pkg)
    ' >/dev/null
}

remove_legacy_npm_package_dir() {
  pkg="$1"
  pkg_dir="${legacy_npm_prefix}/lib/node_modules/$pkg"
  if [ -e "$pkg_dir" ] || [ -L "$pkg_dir" ]; then
    echo "Removing legacy npm package residue $pkg..."
    rm -rf "$pkg_dir"
  fi
  case "$pkg" in
  @*/*)
    scope="${pkg%%/*}"
    rmdir "${legacy_npm_prefix}/lib/node_modules/$scope" 2>/dev/null || true
    ;;
  esac
}

remove_legacy_npm_shim() {
  shim="${pnpm_bin}/$1"
  if [ -L "$shim" ]; then
    target=$(readlink "$shim" || true)
    case "$target" in
    "${legacy_npm_prefix}/lib/node_modules/"* | ../lib/node_modules/*)
      echo "Removing legacy npm shim $1..."
      rm -f "$shim"
      ;;
    esac
  elif [ -f "$shim" ] &&
    { grep -Fq "${legacy_npm_prefix}/lib/node_modules" "$shim" ||
      grep -Fq "../lib/node_modules" "$shim"; }; then
    echo "Removing legacy npm shim $1..."
    rm -f "$shim"
  fi
}

safe_chain_package="@aikidosec/safe-chain"
overlay_packages=(cf vde-layout vde-monitor)

legacy_npm_packages=(
  "$safe_chain_package"
  "ctx7" # Retired CLI: remove old npm installs during the next switch.
  "${overlay_packages[@]}"
)
legacy_npm_shims=(
  "aikido-bun"
  "aikido-bunx"
  "aikido-npm"
  "aikido-npx"
  "aikido-pip"
  "aikido-pip3"
  "aikido-pipx"
  "aikido-pnpm"
  "aikido-pnpx"
  "aikido-poetry"
  "aikido-python"
  "aikido-python3"
  "aikido-uv"
  "aikido-uvx"
  "aikido-yarn"
  "cf"
  "cloudflare"
  "ctx7"
  "devcontainer"
  "safe-chain"
  "vde-layout"
  "vde-monitor"
  "vde-monitor-hook"
)

for pkg in "${legacy_npm_packages[@]}"; do
  remove_legacy_npm_package_dir "$pkg"
done
for shim in "${legacy_npm_shims[@]}"; do
  remove_legacy_npm_shim "$shim"
done
rmdir "${legacy_npm_prefix}/lib/node_modules" 2>/dev/null || true
rmdir "${legacy_npm_prefix}/lib" 2>/dev/null || true

# Install/update Safe Chain first, then use its explicit pnpm wrapper for
# package-changing operations in this non-interactive activation script.
if pnpm_package_installed "$safe_chain_package"; then
  safe_chain_was_installed=1
else
  safe_chain_was_installed=0
fi
safe_chain="${pnpm_bin}/safe-chain"
echo "Installing/updating $safe_chain_package..."
# A failed add must not exit under set -e before this handler. Without a
# safe-chain binary the guard is missing (exit 3, activation fails). With one,
# stop the script with exit 1 so pnpm.nix only warns; nothing else runs.
if ! "$pnpm" add -g "$safe_chain_package"; then
  if [ ! -x "$safe_chain" ]; then
    echo "Installing $safe_chain_package failed and no $safe_chain is present" >&2
    guard_missing=1
    exit 3
  fi
  echo "Updating $safe_chain_package failed; stopping the pnpm globals step" >&2
  exit 1
fi
if [ ! -x "$safe_chain" ]; then
  echo "Expected $safe_chain after installing $safe_chain_package" >&2
  # Guard missing: exit 3 must fail activation (see the contract at the top).
  guard_missing=1
  exit 3
fi
if [ "$safe_chain_was_installed" -eq 0 ] || [ ! -f "${home_dir}/.safe-chain/scripts/init-posix.sh" ]; then
  "$safe_chain" setup
fi
guarded_pnpm="${pnpm_bin}/aikido-pnpm"
if [ ! -x "$guarded_pnpm" ]; then
  echo "Expected $guarded_pnpm after installing $safe_chain_package" >&2
  # Guard missing: exit 3 must fail activation (see the contract at the top).
  guard_missing=1
  exit 3
fi
export SAFE_CHAIN_LOGGING=silent
export SAFE_CHAIN_MINIMUM_PACKAGE_AGE_HOURS="$pnpm_minimum_release_age_hours"

# Remove former dotfiles globals so their shims cannot shadow Nix.
for pkg in "${overlay_packages[@]}"; do
  if pnpm_package_installed "$pkg"; then
    "$guarded_pnpm" remove -g "$pkg"
  fi
done
