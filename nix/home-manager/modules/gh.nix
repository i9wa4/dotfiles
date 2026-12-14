{ pkgs, ... }:
{
  programs.gh = {
    enable = true;
    extensions = [ pkgs.gh-actions-lock ];
    settings = {
      expiring_credentials = "enabled";
      telemetry = "disabled";
    };
  };
}
