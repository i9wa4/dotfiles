{ buildGoModule, go_1_26 }:
(buildGoModule.override { go = go_1_26; }) {
  pname = "dotfiles-go-tools";
  version = "0-unstable";
  src = ../../tools/go;
  vendorHash = "sha256-krODot3cDHsIGFNrvMy9LyJC/JA07ummNR+J0EdF+q4=";

  preCheck = ''
    go vet ./...
  '';
}
