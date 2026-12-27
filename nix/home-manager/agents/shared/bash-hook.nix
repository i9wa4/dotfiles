{
  pkgs,
  scriptsDir,
  guard ? pkgs.callPackage ../../../packages/go-tools.nix { },
  claude ? false,
  deadline ? "20s",
}:
let
  # Convert startup errors and stalls to a blocking exit before the client timeout.
  wrapper = pkgs.writeShellScript "check-bash" ''
    ${pkgs.coreutils}/bin/timeout -k 1s ${deadline} ${guard}/bin/shell-guard "${scriptsDir}" || {
      echo "Bash policy did not pass. Command blocked." >&2
      exit 2
    }
  '';
  hook = {
    type = "command";
    command = toString wrapper;
    statusMessage = "Checking Bash policy";
    timeout = 30;
  }
  // pkgs.lib.optionalAttrs claude { onFailure = "block"; };
in
[
  {
    matcher = "Bash";
    hooks = [ hook ];
  }
]
