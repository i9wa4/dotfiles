{
  pkgs,
  scriptsDir,
  claude ? false,
  deadline ? "20s",
}:
let
  guard = pkgs.callPackage ../../../packages/shell-guard.nix { };
  policy = pkgs.writeShellScript "bash-policy" ''
    event=$(${pkgs.coreutils}/bin/cat) || exit 2
    ${guard}/bin/shell-guard <<<"$event" || exit 2
    exec ${pkgs.bash}/bin/bash "${scriptsDir}/pretooluse-deny-bash.sh" <<<"$event"
  '';
  # Convert startup errors and stalls to a blocking exit before the client timeout.
  wrapper = pkgs.writeShellScript "check-bash" ''
    ${pkgs.coreutils}/bin/timeout -k 1s ${deadline} ${policy} || {
      echo "Bash policy did not pass. Command blocked." >&2
      exit 2
    }
  '';
  hook =
    {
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
