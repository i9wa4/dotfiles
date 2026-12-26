# reco CLI from the v0.4.5 upstream release binaries.
{
  lib,
  stdenvNoCC,
  fetchurl,
  system,
}:
let
  version = "0.4.5";
  sources = {
    aarch64-darwin = {
      asset = "reco_0.4.5_darwin_arm64";
      hash = "sha256-+l70ftxXcCsyJxJ7wVLUBQyGZ++keOfzFoCLj8f1Keg=";
    };
    x86_64-linux = {
      asset = "reco_0.4.5_linux_amd64";
      hash = "sha256-fUrzdw3aQ/bWokl6FOfXiUve1Ju2zKBhQ4IJwhv/BoQ=";
    };
    aarch64-linux = {
      asset = "reco_0.4.5_linux_arm64";
      hash = "sha256-KhZNdDN8mx22Yzou55RUQqgZLEAHlJMBrrpkQKrwlAY=";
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
