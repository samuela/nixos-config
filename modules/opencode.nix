{ unstablePkgs, ... }:

{
  # Install the CLI without running the web service or opening a firewall port.
  environment.systemPackages = [ unstablePkgs.opencode ];
}
