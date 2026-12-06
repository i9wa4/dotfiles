# Waza CLI from upstream release binaries.
# TODO: Remove this custom package once Waza is available from nixpkgs.
{
  lib,
  stdenvNoCC,
  fetchurl,
  system,
}:
let
  version = "0.42.2";
  sources = {
    aarch64-darwin = {
      asset = "waza-darwin-arm64";
      hash = "sha256-028RzD/W+/uc+j9Q80ICT1/SFJ0XkkXGR1YmDRvw3oo=";
    };
    aarch64-linux = {
      asset = "waza-linux-arm64";
      hash = "sha256-fcma9WRGDnurkmihQHb33TUISFDbOazP0GfhbaXxgcM=";
    };
    x86_64-linux = {
      asset = "waza-linux-amd64";
      hash = "sha256-xEsPQ6c4X4IvM6JvkrQ38HNwWx3+cXPHFXtd4iNeR90=";
    };
  };
  source = sources.${system} or (throw "waza: unsupported system ${system}");
in
stdenvNoCC.mkDerivation {
  pname = "waza";
  inherit version;

  src = fetchurl {
    url = "https://github.com/microsoft/waza/releases/download/v${version}/${source.asset}";
    inherit (source) hash;
  };

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/waza"
    runHook postInstall
  '';

  meta = {
    description = "CLI / Framework for Agent Skills";
    homepage = "https://github.com/microsoft/waza";
    license = lib.licenses.mit;
    mainProgram = "waza";
    platforms = builtins.attrNames sources;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
