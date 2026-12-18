# Run from a clean checkout: nix-build tests/pi-follow-up.nix --no-out-link --option builders ''
let
  nixpkgs = import ../nix/pinned-nixpkgs-path.nix;
  homePi = host:
    let
      system = import (nixpkgs + "/nixos/lib/eval-config.nix") {
        modules = [ (../hosts + "/${host}/configuration.nix") ];
      };
      packages = system.config.home-manager.users.skainswo.home.packages;
      matches = builtins.filter (p: (p.pname or null) == "pi-coding-agent") packages;
    in
    assert builtins.length matches == 1;
    builtins.head matches;
  patched = homePi "luminous-lemon";
  stock = homePi "tropical-turnip";
  patchNames = pi: map (patch: patch.name or (baseNameOf patch)) (pi.patches or [ ]);
in
assert patched.version == stock.version;
assert patched.drvPath != stock.drvPath;
assert patchNames patched == patchNames stock ++ [
  "pi-follow-up-status.patch"
  "allegra-queue-v1-compat.patch"
  "allegra-reload-provenance.patch"
];
patched
