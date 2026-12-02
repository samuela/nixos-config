# nix-build tests/mt7921-join-roc.nix --no-out-link --option builders ''
# Apply the pinned upstream fix to this host's actual kernel source, then test
# its C decision branches. This is not a full kernel build or a hardware test.
let
  nixpkgs = import ../nix/pinned-nixpkgs-path.nix;
  system = import (nixpkgs + "/nixos/lib/eval-config.nix") {
    modules = [ ../hosts/tropical-turnip/configuration.nix ];
  };
  inherit (system) pkgs;
  inherit (pkgs) lib;
  cfg = system.config;
  kernel = cfg.boot.kernelPackages.kernel;
  fixes = builtins.filter (
    p: p.name == "mt7921-keep-join-roc-until-authorized"
  ) cfg.boot.kernelPatches;
  diagnostic = lib.findFirst (p: p.name == "diagnostic-kernel-config") null cfg.boot.kernelPatches;
  requiredDiagnostics = [
    "DEBUG_KERNEL"
    "DEBUG_LIST"
    "KASAN"
    "PROVE_LOCKING"
    "DEBUG_SPINLOCK"
    "GENERIC_IRQ_DEBUGFS"
    "FTRACE"
    "FUNCTION_TRACER"
    "FUNCTION_GRAPH_TRACER"
    "DYNAMIC_DEBUG"
  ];
  base = "drivers/net/wireless/mediatek/mt76";
in
assert kernel.version == "7.2.8";
assert builtins.length fixes == 1;
assert kernel.stdenv.cc.isClang;
assert builtins.all (
  name: diagnostic.structuredExtraConfig.${name} == lib.kernel.yes
) requiredDiagnostics;
assert diagnostic.structuredExtraConfig.LOCKDEP_CHAINS_BITS == lib.kernel.freeform "18";
assert cfg.boot.kernel.sysctl."kernel.sysrq" == 24;
assert cfg.hardware.mt7922Firmware.usePrevious == false;
assert cfg.networking.networkmanager.package.version == "1.58.1";
pkgs.runCommandCC "mt7921-join-roc-check"
  {
    nativeBuildInputs = [
      pkgs.gnutar
      pkgs.xz
      pkgs.patch
      pkgs.python3
    ];
  }
  ''
    ulimit -c 0
    mkdir before after
    tar -xJf ${kernel.src} -C before --strip-components=1 --wildcards \
      '*/${base}/mt7921/main.c' '*/${base}/mt792x.h'
    cp -R before/. after/
    patch --batch --fuzz=0 --no-backup-if-mismatch -d after -p1 < ${(builtins.head fixes).patch}
    python3 ${./check_mt7921_join_roc.py} before after "$out"
    # Reversal must recover every original byte: no accidental source changes.
    cp -R after reversed
    patch --batch --fuzz=0 --no-backup-if-mismatch --reverse -d reversed -p1 < ${(builtins.head fixes).patch}
    diff -r before reversed
    cp ${(builtins.head fixes).patch} "$out/upstream.patch"
  ''
