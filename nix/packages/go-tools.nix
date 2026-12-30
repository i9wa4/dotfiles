{
  buildGoModule,
  gitMinimal,
  jq,
  makeBinaryWrapper,
  go_1_27,
}:
(buildGoModule.override { go = go_1_27; }) {
  pname = "dotfiles-go-tools";
  version = "0-unstable";
  # The default source name "go" would unpack into the builder's GOPATH.
  src = builtins.path {
    name = "go-tools";
    path = ../../tools/go;
  };
  vendorHash = null;
  env.GOTOOLCHAIN = "local";
  # Build ./... together and reuse the trimmed build cache for tests.
  subPackages = [ "..." ];
  nativeBuildInputs = [ makeBinaryWrapper ];
  nativeCheckInputs = [ gitMinimal ];
  checkFlags = [ "-trimpath" ];

  postInstall = ''
    wrapProgram "$out/bin/heartbeat-enqueue" --prefix PATH : ${jq}/bin
    ln -s repo-status "$out/bin/ghq-repo-status"
  '';

  preCheck = ''
    go vet ./...
  '';
}
