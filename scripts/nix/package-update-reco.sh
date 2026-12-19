#!/usr/bin/env bash
set -euo pipefail

repo="${RECO_REPO:-tmknom/reco}"
target="${RECO_NIX_FILE:-nix/packages/reco.nix}"
gh_bin="${RECO_GH:-gh}"
nix_bin="${RECO_NIX:-nix}"

tag="${RECO_TAG:-}"
if [[ -z $tag ]]; then
  tag="$(
    "$gh_bin" release list --repo "$repo" --limit 100 --json tagName,isPrerelease \
      --jq 'map(select(.isPrerelease | not) | select(.tagName | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))) | .[0].tagName // ""'
  )"
fi
if [[ -z $tag ]]; then
  echo "package-update-reco: no stable CLI release tag found in $repo" >&2
  exit 1
fi
version="${tag#v}"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
"$gh_bin" release download --repo "$repo" "$tag" -p SHA256SUMS -D "$tmp_dir" --clobber >/dev/null
checksums="$tmp_dir/SHA256SUMS"

hash_for() {
  local asset="$1"
  local hex
  hex="$(awk -v asset="$asset" '$2 == asset { print $1 }' "$checksums")"
  if [[ -z $hex ]]; then
    echo "package-update-reco: checksum for $asset not found in $repo $tag" >&2
    return 1
  fi
  "$nix_bin" hash convert --hash-algo sha256 --from base16 --to sri "$hex"
}

darwin_arm64_hash="$(hash_for "reco_${version}_darwin_arm64")"
linux_amd64_hash="$(hash_for "reco_${version}_linux_amd64")"
linux_arm64_hash="$(hash_for "reco_${version}_linux_arm64")"

generated="$tmp_dir/reco.nix"
cat >"$generated" <<EOF
# reco CLI from the v${version} upstream release binaries.
{
  lib,
  stdenvNoCC,
  fetchurl,
  system,
}:
let
  version = "$version";
  sources = {
    aarch64-darwin = {
      asset = "reco_${version}_darwin_arm64";
      hash = "$darwin_arm64_hash";
    };
    x86_64-linux = {
      asset = "reco_${version}_linux_amd64";
      hash = "$linux_amd64_hash";
    };
    aarch64-linux = {
      asset = "reco_${version}_linux_arm64";
      hash = "$linux_arm64_hash";
    };
  };
  source = sources.\${system} or (throw "reco: unsupported system \${system}");
in
stdenvNoCC.mkDerivation {
  pname = "reco";
  inherit version;

  src = fetchurl {
    url = "https://github.com/tmknom/reco/releases/download/v\${version}/\${source.asset}";
    inherit (source) hash;
  };

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 "\$src" "\$out/bin/reco"
    runHook postInstall
  '';

  meta = {
    description = "Repository Configurator CLI";
    homepage = "https://github.com/tmknom/reco";
    license = lib.licenses.asl20;
    mainProgram = "reco";
    platforms = builtins.attrNames sources;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
EOF

mkdir -p "$(dirname "$target")"
if [[ -f $target ]] && cmp -s "$generated" "$target"; then
  echo "reco.nix already at $tag"
else
  install -m 0644 "$generated" "$target"
  echo "updated $target to $tag"
fi
