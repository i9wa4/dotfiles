{ buildGoModule }:
buildGoModule {
  pname = "dotfiles-go-tools";
  version = "0-unstable";
  # The default source name "go" would unpack into the builder's GOPATH.
  src = builtins.path {
    name = "go-tools";
    path = ../../tools/go;
  };
  vendorHash = "sha256-jky3/jRGuTSfQuPu2oSA9/ThZlS9xsqmUpWkYX9eOUw=";

  postInstall = ''
    ln -s repo-status "$out/bin/ghq-repo-status"
  '';

  preCheck = ''
    go vet ./...
  '';
}
