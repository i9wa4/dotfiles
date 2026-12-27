{
  buildGoModule,
  gitMinimal,
}:
buildGoModule {
  pname = "dotfiles-go-tools";
  version = "0-unstable";
  # The default source name "go" would unpack into the builder's GOPATH.
  src = builtins.path {
    name = "go-tools";
    path = ../../tools/go;
  };
  vendorHash = null;
  # Build ./... together and reuse the trimmed build cache for tests.
  subPackages = [ "..." ];
  nativeCheckInputs = [ gitMinimal ];
  checkFlags = [ "-trimpath" ];

  postInstall = ''
    ln -s repo-status "$out/bin/ghq-repo-status"
  '';

  preCheck = ''
    go vet ./...
  '';
}
