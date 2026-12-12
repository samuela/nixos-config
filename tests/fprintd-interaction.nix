# Run: nix-build tests/fprintd-interaction.nix --no-out-link --option builders ''
let
  nixpkgs = import ../nix/pinned-nixpkgs-path.nix;
  host = import (nixpkgs + "/nixos/lib/eval-config.nix") {
    modules = [ ../hosts/tropical-turnip/configuration.nix ];
  };
  inherit (host) pkgs;
  inherit (host.config.services.fprintd) package enable;
in
assert enable;
pkgs.runCommand "fprintd-interaction-check"
  {
    nativeBuildInputs = [
      pkgs.dbus
      pkgs.gobject-introspection
      (pkgs.python3.withPackages (p: [ p.python-dbusmock p.pygobject3 p.pycairo ]))
    ];
    buildInputs = [ pkgs.libfprint pkgs.gusb ];
    FPRINT_BUILD_DIR = "${package}/libexec";
    PYTHONPATH = "${package.src}/tests";
  }
  ''
    export HOME=$TMPDIR
    python3 ${./check_fprintd_interaction.py}
    touch "$out"
  ''
