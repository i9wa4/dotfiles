# reco CLI from the v0.4.4 upstream release binaries.
{
  lib,
  stdenvNoCC,
  fetchurl,
  system,
}:
let
  version = "0.4.4";
  sources = {
    aarch64-darwin = {
      asset = "reco_0.4.4_darwin_arm64";
      hash = "sha256-/7ZLdvxMMbfJBa+1hJqjMg2T70kPqRuaredVNAMpfDo=";
    };
    x86_64-linux = {
      asset = "reco_0.4.4_linux_amd64";
      hash = "sha256-Jc0lZSQPY0m1EzbU5Xmi5jon84VPk2MmZRoQrkNaNU4=";
    };
    aarch64-linux = {
      asset = "reco_0.4.4_linux_arm64";
      hash = "sha256-lpFmo8QePJYBjZVYi2pvQwK35fh5rRwOq8003ds8bkI=";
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
