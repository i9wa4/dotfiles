{ buildGoModule, go_1_26 }:
(buildGoModule.override { go = go_1_26; }) {
  pname = "dotfiles-go-tools";
  version = "0-unstable";
  # The default source name "go" would unpack into the builder's GOPATH.
  src = builtins.path {
    name = "go-tools";
    path = ../../tools/go;
  };
  vendorHash = "sha256-krODot3cDHsIGFNrvMy9LyJC/JA07ummNR+J0EdF+q4=";

  preCheck = ''
    go vet ./...
  '';
}
