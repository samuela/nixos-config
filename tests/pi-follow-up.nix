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
  basePatches = stock.patches or [ ];
  backports = (import (nixpkgs + "/lib")).drop (builtins.length basePatches) patched.patches;
  pinned = patch:
    builtins.isAttrs patch && patch.outputHashMode == "flat"
    && builtins.match "sha256-[A-Za-z0-9+/]{43}=" patch.outputHash != null
    && builtins.match "https://github[.]com/(earendil-works|samuela)/pi/commit/[0-9a-f]{40}[.]patch" patch.url != null;
in
assert patched.version == stock.version;
assert patched.drvPath != stock.drvPath;
assert patched.patchFlags == [ "-p1" "--fuzz=0" ];
assert patched.patches == basePatches ++ backports;
assert builtins.all pinned backports;
assert map (p: p.name) backports == [
  "pi-follow-up-status.patch"
  "pi-submission-provenance.patch"
  "pi-reload-origin.patch"
];
patched
