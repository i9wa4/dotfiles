# reco CLI from the v0.4.3 upstream release binaries.
{
  lib,
  stdenvNoCC,
  fetchurl,
  system,
}:
let
  version = "0.4.3";
  sources = {
    aarch64-darwin = {
      asset = "reco_0.4.3_darwin_arm64";
      hash = "sha256-zQm1aGFx4nMBS18auf0vGtQBHX05O5+hNM9VShE5+ts=";
    };
    x86_64-linux = {
      asset = "reco_0.4.3_linux_amd64";
      hash = "sha256-x2pw+tRYQ7X7Uy4g6luiEixIjf0lJb2WDJd9r0Vm1gY=";
    };
    aarch64-linux = {
      asset = "reco_0.4.3_linux_arm64";
      hash = "sha256-gajXFiimz+oo0KvNSYaqL+GEmUqugsIpzgqSJweKj1w=";
    };
  };
  source = sources.${system} or (throw "reco: unsupported system ${system}");
in
stdenvNoCC.mkDerivation {
  pname = "reco";
  inherit version;

  src = fetchurl {
    url = "https://github.com/tmknom/reco/releases/download/v${version}/${source.asset}";
    inherit (source) hash;
  };

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/reco"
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
