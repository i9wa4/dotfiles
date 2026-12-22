{ go, fetchurl }:
# Backport nixpkgs staging-next until the default Go includes the security fixes.
if go.version != "1.27.4" then
  go
else
  go.overrideAttrs (
    final: _: {
      version = "1.27.5";
      src = fetchurl {
        url = "https://go.dev/dl/go${final.version}.src.tar.gz";
        hash = "sha256-cri6xmlmaxpycG8HA7q/iTbzFhg6/UzcR5rbKlmzR3k=";
      };
    }
  )
