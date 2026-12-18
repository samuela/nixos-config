# Configuration for luminous-lemon (ThinkPad L13 Gen 1)
{ config, pkgs, ... }:

let
  # Last updated 2025-12-12
  nixos-hardware = builtins.fetchTarball "https://github.com/NixOS/nixos-hardware/archive/9154f4569b6cdfd3c595851a6ba51bfaa472d9f3.tar.gz";
in
{
  imports = [
    "${nixos-hardware}/lenovo/thinkpad/l13"
    ./hardware-configuration.nix
    ../../modules/core.nix
    ../../modules/home-assistant.nix
    ../../modules/openclaw.nix
    ../../modules/opencode.nix
    ../../modules/oom-mitigations.nix
    ../../modules/restic-backup.nix
  ];

  networking.hostName = "luminous-lemon";

  # Backport the extension APIs on this host only. Recheck the stack on Pi upgrades.
  _module.args.homePiFromPin = nixpkgs:
    let
      piPkgs = import nixpkgs { system = "x86_64-linux"; config = { }; overlays = [ ]; };
      pi = piPkgs.pi-coding-agent;
      # Follow-up submission status: https://github.com/earendil-works/pi/pull/13318
      observer = piPkgs.fetchpatch2 {
        name = "pi-follow-up-status.patch";
        url = "https://github.com/earendil-works/pi/commit/f386fcacb4a15b02ff41e8251052bce632453bed.patch";
        hash = "sha256-h1Et6sMluLPo6ogAJv9jHWGxHO99rL9xJR4GU87SR7Y=";
      };
      # The closed draft predates these two follow-up commits on the fork.
      provenance = piPkgs.fetchpatch2 {
        name = "pi-submission-provenance.patch";
        url = "https://github.com/samuela/pi/commit/4831d3fd4d93ea765151c6d8f5aa253fa66bbb84.patch";
        hash = "sha256-gQRS5xLzeFAiijBO8fQ5ob7olmyuJsDcZWlAu/MppE0=";
      };
      reloadOrigin = piPkgs.fetchpatch2 {
        name = "pi-reload-origin.patch";
        url = "https://github.com/samuela/pi/commit/8868461df022a98661a6586e823ffa5d6227c881.patch";
        hash = "sha256-77BCn1sgOcP6CjZuVBj1DpeO/3ejwPhUuDamko1Q0bU=";
      };
    in
    assert pi.version == "1.10.0";
    assert pi.drvPath == "/nix/store/9l1d6s7mshmdyqkchal8y69dhjbafjj7-pi-coding-agent-1.10.0.drv";
    pi.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ observer provenance reloadOrigin ];
      patchFlags = [ "-p1" "--fuzz=0" ];
    });

  # 7.2.8 in the nixos-26.05 pin; includes the DSA-6528-1 kernel fixes.
  boot.kernelPackages = pkgs.linuxPackages_7_2;

  services.resticBackup.enable = true;

  # Allegra's ESP32 board streams audio over USB serial (/dev/ttyACM*).
  users.users.skainswo.extraGroups = [ "dialout" ];

  # Follow upstream throttled master until a release after v0.11 lands in nixpkgs.
  # We need a6a95bd, which makes temperature-only configs work by skipping the
  # MSR_PKG_POWER_LIMIT write when PL1/PL2 are omitted. v0.11 logs that package
  # power limits are disabled, then crashes with KeyError: 'MSR_PKG_POWER_LIMIT'.
  nixpkgs.overlays = [
    (_final: prev: {
      throttled =
        assert prev.throttled.version == "0.11"
          || throw "nixpkgs throttled is ${prev.throttled.version}; revisit the local upstream-master overlay";
        prev.throttled.overrideAttrs (_old: {
          version = "unstable-2026-04-20";
          src = prev.fetchFromGitHub {
            owner = "erpalma";
            repo = "throttled";
            rev = "9813d814ae9540a8d3d166d22bf8afe458d323e6";
            hash = "sha256-HCC2RlMpsJMRDnqThOTQsEihuuMU9VWtdD4Yggl/jo4=";
          };
        });
    })
  ];

  # Server mode: never suspend or hibernate
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowSuspendThenHibernate = "no";
    AllowHybridSleep = "no";
  };

  # Postmortem, 2026-04-23:
  # An 8-way Rust build pinned all cores long enough to hit the firmware thermal
  # cutoff and force a hardware-protection shutdown. The goal here is to make
  # the machine back off earlier so ordinary throttling happens before the
  # firmware's final emergency poweroff.
  #
  # thermald: asks the kernel/firmware to cool the machine earlier as temps rise.
  # tlp: sets CPU boost/performance policy and caps max perf where needed.
  # throttled: enforces Intel package power and temperature targets directly.
  #
  # This machine lives on wall power, so keep one explicit thermal policy on
  # both AC and battery and do not rely on power-source detection for safety.
  services.thermald = {
    enable = true;
    ignoreCpuidCheck = true;
  };
  services.tlp.enable = true;
  services.throttled.enable = true;

  services.tlp.settings = {
    CPU_BOOST_ON_AC = 1;
    CPU_HWP_DYN_BOOST_ON_AC = 1;
    CPU_MAX_PERF_ON_AC = 100;
    CPU_ENERGY_PERF_POLICY_ON_AC = "performance";
    PLATFORM_PROFILE_ON_AC = "performance";
  };

  services.throttled.extraConfig = ''
    [GENERAL]
    Enabled: True
    Sysfs_Power_Path: /sys/class/power_supply/ADP1/online
    Autoreload: True

    [BATTERY]
    Update_Rate_s: 30
    Trip_Temp_C: 85
    cTDP: 0
    Disable_BDPROCHOT: False

    [AC]
    Update_Rate_s: 5
    Trip_Temp_C: 85
    cTDP: 0
    Disable_BDPROCHOT: False

    [UNDERVOLT.BATTERY]
    CORE: 0
    GPU: 0
    CACHE: 0
    UNCORE: 0
    ANALOGIO: 0

    [UNDERVOLT.AC]
    CORE: 0
    GPU: 0
    CACHE: 0
    UNCORE: 0
    ANALOGIO: 0
  '';

  # throttled's built-in Autoreload checks file mtime, but Nix store-backed
  # config files have a normalized timestamp, so runtime reload never notices a
  # rebuild. Force a service restart when the generated config changes.
  systemd.services.throttled.restartTriggers = [ config.environment.etc."throttled.conf".source ];

  # Tailscale SSH
  # Enable nix-ld for running dynamically linked binaries (e.g. VS Code Remote server)
  programs.nix-ld.enable = true;
  services.tailscale.extraSetFlags = [ "--ssh" ];
}
