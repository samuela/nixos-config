# Shared core configuration for all hosts.
# Host-specific configuration should import this module.
{ config, lib, pkgs, homePiFromPin, ... }:

let
  # Require hybrid post-quantum key exchange in native OpenSSH, in both directions.
  pqKexAlgorithms = [
    "mlkem768x25519-sha256"
    "sntrup761x25519-sha512"
    "sntrup761x25519-sha512@openssh.com"
  ];

  # Official Jujutsu flake, pinned to the v0.44.0 release commit.
  jujutsuFlake = builtins.getFlake "github:jj-vcs/jj/af45d57de7163cc5f17f3df178a31577e4951ea3";
  jujutsuPackage =
    jujutsuFlake.packages.${pkgs.stdenv.hostPlatform.system}.jujutsu.overrideAttrs
      (old: {
        # v0.44.0 has one nondeterministic test that assumes a stable graph
        # adjacency order. The other 3,315 tests passed in the failed build.
        checkFlags = (old.checkFlags or [ ]) ++ [
          "--skip"
          "test_converge::test_build_truncated_evolution_graph"
        ];
      });

  # Tracking release-26.05 branch. Last updated 2026-06-05
  home-manager = builtins.fetchTarball "https://github.com/nix-community/home-manager/archive/e28654b71096e08c019d4861ca26acb646f583d8.tar.gz";

  # Tracking release-26.05 branch. Last updated 2026-06-05
  stylix = builtins.fetchTarball "https://github.com/nix-community/stylix/archive/aacc65706d523528aed81f55c2c780aaeb541d55.tar.gz";

  # Pin Noctalia independently of the system package set.
  noctaliaSrc = builtins.fetchTarball {
    url = "https://github.com/noctalia-dev/noctalia/archive/refs/tags/v5.4.1.tar.gz";
    sha256 = "0ih3aizacgi1v5b5qq907p3j6vsx0wjvnf9hc9gqwasb1dqir8cg";
  };
  # Use Noctalia's pinned nixpkgs so its binary cache remains available.
  noctalia = import noctaliaSrc { };

  macOSTerminalBell = pkgs.fetchurl {
    url = "https://github.com/extratone/macOSsystemsounds/raw/main/aiff/Tink.aiff";
    hash = "sha256-tjTpwDvc5BNTOlH8MtimMbOahiGx7o+asYJbbKBDFwI=";
  };

  # Tracking nixpkgs master branch. Last updated 2026-09-17.
  unstable-nixpkgs-src = builtins.fetchTarball {
    url = "https://github.com/NixOS/nixpkgs/archive/a32edd7654519351e48e80372a928df336394670.tar.gz";
    sha256 = "sha256-RjR8AyvGlWuw16XRj7C1YDEw4E27ciuyPeB2nDMzgTU=";
  };

  # OpenClaw alone tracks nixos-unstable (2026-11-13), overridden from its
  # packaged 2026.10.5 to 2026.11.4. Keep the shared unstable package set on
  # its existing pin.
  openclaw-nixpkgs-src = builtins.fetchTarball {
    url = "https://github.com/NixOS/nixpkgs/archive/d5cc6833999746cffdfe0598f7bc801a57b887a9.tar.gz";
    sha256 = "sha256-Wpz/7x/YWnDIBu7yj6ixe8j6fIMsidd9Y+o1PqPF3iM=";
  };
  openclaw-pkgs = import openclaw-nixpkgs-src {
    inherit (pkgs.stdenv.hostPlatform) system;
    config = {
      allowUnfree = true;
      permittedInsecurePackages = [ "openclaw-2026.11.4" ];
    };
    overlays = [
      (_final: prev: {
        openclaw = (prev.openclaw.override { version = "2026.11.4"; }).overrideAttrs (old: {
          src = old.src.override { hash = "sha256-R3q8kRgXm7idp0RG7lGJBSzrWyvYF+nxSBxpmGD3pg8="; };
          pnpmDepsHash = "sha256-gOP28OmU1l7hyf4fDEqfvndXmmCSGvfGj8x+1r9FmGY=";
          # 2026.11.4's full build already builds the UI with the backend identity.
          # A second, gitless UI build generates a different identity and causes 503s.
          buildPhase =
            assert pkgs.lib.assertMsg (
              builtins.length (pkgs.lib.splitString "pnpm ui:build\n" old.buildPhase) == 2
              && pkgs.lib.hasInfix "pnpm build\npnpm ui:build\n" old.buildPhase
            ) "OpenClaw build recipe changed; revisit the redundant UI build removal";
            pkgs.lib.replaceStrings [ "pnpm build\npnpm ui:build\n" ] [ "pnpm build\n" ] old.buildPhase;
          # 2026.11.4 links the workspace-only solid-lint tool, which is not installed.
          preFixup = "rm $out/lib/openclaw/node_modules/.pnpm/node_modules/@openclaw/solid-lint";
        });
      })
    ];
  };

  unstable-pkgs = import unstable-nixpkgs-src {
    config.allowUnfree = true;
  };

  # Newer Signal Desktop and OpenSSH (stable hybrid signatures in 10.6+).
  signal-and-ssh-pkgs = import (builtins.fetchTarball {
    url = "https://github.com/NixOS/nixpkgs/archive/478c8314389ef60a6286b825d8ab363ab62f73bd.tar.gz";
    sha256 = "sha256-5srci57zsJ5GoJXaLjCpxTUI/D8FJTt+uDCcC4gMcC0=";
  }) { inherit (pkgs.stdenv.hostPlatform) system; };

  # Tracking nixpkgs master for Claude Code only. Last updated 2026-10-19.
  # Claude Code cuts releases several times a week, so it carries its own pin
  # and the shared unstable package set stays where it is.
  claude-code-nixpkgs-src = builtins.fetchTarball {
    url = "https://github.com/NixOS/nixpkgs/archive/8ad503e1c10db0a0ec6de8f83ce2d4ee62ebdee9.tar.gz";
    sha256 = "sha256-acqZbGIXGzr5GqTTZdd/i4F8QtMNnhkEit/aXR3fgO8=";
  };
  claude-code-pkgs = import claude-code-nixpkgs-src {
    inherit (pkgs.stdenv.hostPlatform) system;
    config.allowUnfree = true;
  };

  # Pin Pi 1.10.0 independently of the system and other tools' package sets.
  pi-nixpkgs-src = builtins.fetchTarball {
    url = "https://github.com/NixOS/nixpkgs/archive/0e38b80e89954d74990f056730ca713b6d95cdd6.tar.gz";
    sha256 = "sha256-9v7b6pvlx1WyNgmmyRbquy/NZUev21epOQBK3x6jFUM=";
  };
  pi-pkgs = import pi-nixpkgs-src {
    inherit (pkgs.stdenv.hostPlatform) system;
  };

  tmuxAgentStatus = pkgs.writeShellApplication {
    name = "tmux-agent-status";
    runtimeInputs = with pkgs; [
      gnugrep
      tmux
    ];
    text = ''
      pane_id="''${1:-}"

      if [ -z "$pane_id" ]; then
        exit 0
      fi

      pane_command="$(tmux display-message -p -t "$pane_id" '#{pane_current_command}' 2>/dev/null || true)"
      if [ "$pane_command" != "codex" ]; then
        exit 0
      fi

      pane_title="$(tmux display-message -p -t "$pane_id" '#{pane_title}' 2>/dev/null || true)"

      case "$pane_title" in
        ⠋*|⠙*|⠹*|⠸*|⠼*|⠴*|⠦*|⠧*|⠇*|⠏*)
          printf '#[fg=green]●#[default]'
          exit 0
          ;;
      esac

      bottom_text="$(tmux capture-pane -p -t "$pane_id" -S -8 2>/dev/null || true)"
      last_nonempty=""
      while IFS= read -r line; do
        if [ -n "$line" ]; then
          last_nonempty="$line"
        fi
      done < <(printf '%s\n' "$bottom_text")

      case "$last_nonempty" in
        "› "*)
          printf '#[fg=cyan]?#[default]'
          exit 0
          ;;
      esac

      if printf '%s\n' "$bottom_text" | grep -Eiq 'Would you like to run the following command|Press enter to confirm or esc to cancel|^› 1\. Yes, proceed'; then
        printf '#[fg=yellow]!#[default]'
      else
        printf '#[fg=cyan]?#[default]'
      fi
    '';
  };
in
{
  _module.args.openclaw-pkgs = openclaw-pkgs;
  _module.args.unstablePkgs = unstable-pkgs;
  _module.args.homePiFromPin = lib.mkDefault (_: pi-pkgs.pi-coding-agent);

  imports = [
    (import "${home-manager}/nixos")
  ];

  # Bootloader.
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.enable = true;
  boot.loader.timeout = 1;

  services.fwupd.enable = true;

  security.polkit.enable = true;

  # Patch niri with niri-wm/niri#4485 ("Clean up layer surfaces when removing
  # outputs", fixes niri-wm/niri#1457). Without it, removing an output before a
  # layer-shell client destroys its per-output surface leaks one MappedLayer +
  # its imported DMA-BUF forever — ~39-86 MiB per lid-close/output-reconnect
  # cycle on this hardware; a 16-day session accumulated ~12 GiB (see
  # samuela/nixos-config#10 for the postmortem). The patch is the exact commit
  # (ecb95377) validated by the matched A/B VM measurement linked from the PR;
  # it applies cleanly to the 26.04 tree (only a line offset in src/niri.rs).
  # Remove this overlay once a niri release containing the fix lands in the
  # nixos-26.05 channel (niri > 26.04).
  nixpkgs.overlays = [
    (_final: prev: {
      # Kitty flag 1 may omit CSI-u modifiers (notably Escape as CSI 27u).
      # Patch the shared package so Home Manager and helper clients agree.
      # https://github.com/tmux/tmux/pull/5796
      # Remove once the pinned release includes the bare-number fix.
      tmux = prev.tmux.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [
          (prev.fetchpatch {
            url = "https://github.com/tmux/tmux/commit/2c298158cff5d9d60c1a4f78f1d0850cd1fa4525.patch";
            hash = "sha256-jzoa9cSXv+2r9J+l74DeGTUkKYUYJdmeHwgb8eE1qos=";
            # Backport only the decoder; tests/test_tmux_csi_u.py covers 3.6a.
            excludes = [ "regress/tty-keys-csi-u.sh" ];
          })
        ];
      });

      niri =
        assert
          prev.niri.version == "26.04"
          || throw "nixpkgs niri is ${prev.niri.version}; revisit the niri#4485 leak-patch overlay";
        prev.niri.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            (prev.fetchpatch {
              url = "https://github.com/niri-wm/niri/commit/ecb953778c1031d0492cc6bc65429449cb32163c.patch";
              hash = "sha256-LiNKTPgNQRfRfv/1bNQT698AUdj1qsSadiKugbmeoBE=";
            })
          ];
        });
    })
  ];

  programs.niri.enable = true;
  # GDM defaults to "gnome-session" when no session is selected and the
  # user's AccountsService record doesn't pin one; on this host that just
  # produces a login loop (no GNOME installed). Pin niri explicitly.
  services.displayManager.defaultSession = "niri";

  # Cap total cgroup memory (niri + all its spawned children) so a future
  # leak trips before exhausting swap and wedging the host (see incident #8
  # for the noctalia precedent and #10 for the 12 GiB niri-layer leak). 8 GiB
  # gives generous headroom for a browser + compositor + terminals while still
  # catching a leak much earlier than swap exhaustion. Children count toward
  # this limit, so it only protects against leaks — not against genuine heavy
  # workloads on their own.
  systemd.user.services.niri.serviceConfig = {
    MemoryMax = "8G";
    MemorySwapMax = "512M";
  };

  services.flatpak.enable = true;

  # Enable networking
  networking.networkmanager.enable = true;

  # Set your time zone.
  time.timeZone = "America/New_York";

  # Flatpak picks the sandbox timezone by lexically matching the /etc/localtime
  # symlink target against $TZDIR, then falling back to /etc/timezone, then UTC.
  # Here /etc/localtime -> /etc/zoneinfo/... while GDM-launched processes (and so
  # niri, and everything niri spawns) inherit TZDIR=/nix/store/...-tzdata-*, so the
  # match never succeeds and every Flatpak app runs in UTC. NixOS ships no
  # /etc/timezone, so write one to catch the fallback.
  environment.etc.timezone.text = "${config.time.timeZone}\n";

  # Select internationalisation properties.
  i18n.defaultLocale = "en_US.UTF-8";

  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Enable the GNOME display manager
  services.displayManager.gdm.enable = true;
  services.gnome.evolution-data-server.enable = true;

  # A keyring is used by VSCode
  # services.gnome.gnome-keyring.enable = true;

  # Enable sound with pipewire.
  services.pulseaudio.enable = false;
  security.rtkit.enable = true; # Enabling rtkit is recommended for audio performance. See https://wiki.nixos.org/wiki/PipeWire
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # If you want to use JACK applications, uncomment this
    #jack.enable = true;

    # Prefer LDAC for highest quality audio performance where possible. This is necessary to get decent behavior out of WH-1000XM5s.
    wireplumber.configPackages = [
      (pkgs.writeTextDir "share/wireplumber/bluetooth.lua.d/51-bluez-config.lua" ''
        bluez_monitor.properties = {
          ["bluez5.enable-sbc-xq"] = true,
          ["bluez5.enable-msbc"] = true,
          ["bluez5.enable-hw-volume"] = true,
          ["bluez5.headset-roles"] = "[ hsp_hs hsp_ag hfp_hf hfp_ag ]",
          ["bluez5.codecs"] = "[ sbc sbc_xq aac ldac ]",
          ["bluez5.default.rate"] = 48000,
          ["bluez5.default.channels"] = 2,
        }
      '')
    ];
  };

  # Bluetooth
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  services.blueman.enable = true;

  # DDC/CI control of external monitor brightness (ddcutil), used by
  # noctalia's brightness service. Loads i2c-dev at boot and grants the i2c
  # group read/write access to /dev/i2c-*.
  hardware.i2c.enable = true;

  # Power management
  powerManagement.enable = true;
  services.upower.enable = true; # needed for noctalia battery widget

  # services.openssh.package defaults to this same client package.
  programs.ssh.package = signal-and-ssh-pkgs.openssh;
  programs.ssh.kexAlgorithms = pqKexAlgorithms;

  # nixbuild.net (ad hoc remote builder only -- not a default builder; see below)
  programs.ssh.extraConfig = ''
    Host eu.nixbuild.net
      PubkeyAcceptedKeyTypes ssh-ed25519
      ServerAliveInterval 60
      IPQoS throughput
      IdentityFile /home/skainswo/.ssh/id_ed25519
  '';
  programs.ssh.knownHosts = {
    nixbuild = {
      hostNames = [ "eu.nixbuild.net" ];
      publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPIQCZc54poJ8vqawd8TraNryQeJnvH1eLpIDgbiqymM";
    };
  };
  # eu.nixbuild.net is intentionally not registered in `nix.buildMachines`, so
  # builds stay local unless a command explicitly opts in. To offload one build:
  #   sudo ./rebuild.sh build --builders "ssh://eu.nixbuild.net x86_64-linux - 100 1 benchmark,big-parallel"
  # (or `--option builders '...'` for other `nix` commands). The SSH host config
  # and known host above are retained for that ad hoc use.
  nix.settings.builders-use-substitutes = true;

  nix.settings.extra-substituters = [
    "https://cache.nixos-cuda.org"
    "https://ploop.cachix.org"
    "https://cache.flox.dev"
  ];
  nix.settings.extra-trusted-public-keys = [
    "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    "ploop.cachix.org-1:i6+Fqarsbf5swqH09RXOEDvxy7Wm7vbiIXu4A9HCg1g="
    "flox-cache-public-1:7F4OyH7ZCnFhcze3fJdfyXYLQw/aV7GEed86nQ7IsOs="
  ];

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
    "dynamic-derivations"
    "ca-derivations"
    "recursive-nix"
  ];
  nix.gc.automatic = true;
  nix.gc.options = "--delete-older-than 30d";

  users.mutableUsers = false;
  users.users.skainswo = {
    isNormalUser = true;
    description = "samuel ainsworth";
    extraGroups = [
      "docker"
      "i2c" # for ddcutil/external monitor brightness control
      "networkmanager"
      "wheel"
    ];
    hashedPassword = pkgs.lib.strings.trim (builtins.readFile ../secrets/skainswo-password.hash);
    shell = pkgs.fish; # See https://discourse.nixos.org/t/how-to-get-vscodes-retry-as-sudo-to-work-on-nixos/68450/5?u=samuela
  };
  programs.fish.enable = true; # Necessary in order to use shell = pkgs.fish

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # services.physlock.enable = true; See https://github.com/NixOS/nixpkgs/issues/473175

  # See https://nixos.wiki/wiki/Steam.
  programs.xwayland.enable = true; # https://github.com/ValveSoftware/steam-for-linux/issues/4924
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
    dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
    localNetworkGameTransfers.openFirewall = true; # Open ports in the firewall for Steam Local Network Game Transfers
  };

  virtualisation.docker.enable = true;

  services.tailscale = {
    enable = true;
    # https://github.com/NixOS/nixpkgs/pull/596873
    # Drop this package-only pin once the system pin includes Tailscale >= 1.106.3.
    package = (import (builtins.fetchTarball {
      url = "https://github.com/samuela/nixpkgs/archive/39ed3f560f09ea292ebab16e447c5d3b4ff3b8f5.tar.gz";
      sha256 = "01mn7gy51z1bn5m3gm4k2fmzi9bl0gq33d71bbprbmw4mzrvwdfc";
    }) {
      inherit (pkgs.stdenv.hostPlatform) system;
      config = { };
      overlays = [ ];
    }).tailscale;
  };
  services.resolved = {
    enable = true; # https://github.com/tailscale/tailscale/issues/4254
    settings.Resolve = {
      FallbackDNS = [ ];
      Domains = [ "~." ];
    };
  };
  # NETGEAR R6700v2 times out on AAAA lookups, so we manually override DNS config.
  networking.nameservers = [
    "1.1.1.1"
    "9.9.9.9"
  ];
  networking.networkmanager.dns = "systemd-resolved";
  networking.useNetworkd = false; # ChatGPT suggested this line is also necessary, and it seems to work for now.

  # Enable Avahi for network service discovery (needed for Chromecast/AirPlay/Miracast)
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    nssmdns6 = true;
    openFirewall = true;
    publish = {
      enable = true;
      addresses = true;
      workstation = true;
      userServices = true;
    };
  };

  # Open firewall ports for Chromecast
  networking.firewall.allowedTCPPorts = [ 8009 ];

  home-manager.useGlobalPkgs = true;
  # Let HM back up (rather than abort on) pre-existing files it wants to manage,
  # e.g. an existing ~/.mozilla/firefox/profiles.ini -> profiles.ini.hm-bak.
  home-manager.backupFileExtension = "hm-bak";
  home-manager.users.skainswo =
    { pkgs, config, ... }:
    let
      shellAliases = {
        e = "code";
        ga = "git add";
        gc = "git commit -m";
        gd = "git diff";
        gs = "git status";
        hs = "hunk show";
        jje = "jj edit";
        ls = "eza --icons=always";
        nd = "nix develop";
        nixpkgs-version = "nix-instantiate --eval -E '(import <nixpkgs> {}).lib.version'";
        ns = "nix-shell";
        o = "xdg-open";
      };
    in
    {
      imports = [
        noctalia.homeModule
        (import stylix).homeModules.stylix
      ];

      stylix.enable = true;
      # `home-manager.useGlobalPkgs = true` causes hm-level `nixpkgs.overlays`
      # to be ignored anyway, so stylix's overlay-based package patching is a
      # no-op. Disable it explicitly to silence the hm warning.
      stylix.overlays.enable = false;
      stylix.image = ../Wallpapers/john-towner-JgOeRuGD_Y4-unsplash.jpg;
      stylix.polarity = "dark";
      stylix.base16Scheme = "${pkgs.base16-schemes}/share/themes/gruvbox-dark-hard.yaml";
      # Fully opaque; disables terminal transparency.
      stylix.opacity.terminal = 1.0;
      stylix.fonts = {
        serif = {
          package = pkgs.dejavu_fonts;
          name = "DejaVu Serif";
        };
        sansSerif = {
          package = pkgs.dejavu_fonts;
          name = "DejaVu Sans";
        };
        # Monospace font for terminals and shell UI.
        monospace = {
          package = pkgs.nerd-fonts.jetbrains-mono;
          name = "JetBrainsMono Nerd Font";
        };
        emoji = {
          package = pkgs.noto-fonts-color-emoji;
          name = "Noto Color Emoji";
        };
        sizes.terminal = 18;
      };

      # Pre-generate caches for fonts installed through Home Manager. Without
      # this, Fontconfig can reuse stale caches when the profile changes.
      fonts.fontconfig.enable = true;

      # Necessary for pkexec to work in VSCode, esp. "Retry as Sudo". See https://nixos.wiki/wiki/Polkit#Authentication_agents.
      systemd.user.services.polkit-gnome-authentication-agent-1 = {
        Unit = {
          Description = "polkit-gnome-authentication-agent-1";
          Wants = [ "graphical-session.target" ];
          After = [ "graphical-session.target" ];
        };
        Install = {
          WantedBy = [ "graphical-session.target" ];
        };
        Service = {
          Type = "simple";
          ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
          Restart = "on-failure";
          RestartSec = 1;
          TimeoutStopSec = 10;
        };
      };

      home.packages = with pkgs; [
        # See https://github.com/NixOS/nixpkgs/issues/436326#issuecomment-3217889408
        claude-code-pkgs.claude-code
        unstable-pkgs.codex
        unstable-pkgs.hunk
        gurk-rs
        unstable-pkgs.mkchromecast
        (homePiFromPin pi-nixpkgs-src)
        unstable-pkgs.vastai
        unstable-pkgs.vscode
        # unstable-pkgs.crush # https://github.com/NixOS/nixpkgs/issues/470068

        apostrophe # default handler for markdown; see xdg.mimeApps below
        brave

        cachix
        chromium
        clang # many rust libs require having a `cc`
        comma
        ddcutil # external monitor brightness via DDC/CI; used by noctalia (brightness.enable_ddcutil)
        elan
        google-cloud-sdk
        impala
        jq
        nautilus # See https://github.com/YaLTeR/niri/issues/1863
        nixfmt # used by the Nix IDE VSCode extension
        nodejs # Vicinae local extensions require a Node runtime.
        obsidian
        kdePackages.okular
        pkg-config # many rust libs require having `pkg-config`
        rustup
        signal-and-ssh-pkgs.signal-desktop
        spotify # doesn't seem to work?
        swaybg # used in spawn-at-startup by niri config
        swayosd # used in keyboard bindings in niri config. for some reason services.swayosd doesn't add it to PATH
        walker # see services.walker below
        wl-mirror # Noctalia's Wayland Screen Mirror plugin
        xwayland-satellite # For steam and other X11 applications. See https://discourse.nixos.org/t/how-to-do-xwayland-on-nixos/57825/11?u=samuela.
      ]
      # used by rust-analyzer vsocde extension
      # ++ [
      #   cargo
      #   rustc
      #   rustfmt
      # ];
      ;

      xdg.desktopEntries.gurk = {
        name = "Gurk";
        genericName = "Signal Client (gurk)";
        exec = "gurk";
        terminal = true;
        categories = [
          "Utility"
          "Network"
          "Chat"
        ];
      };

      home.sessionVariables = {
        PAGER = "less -FE"; # For some reason this would be cat otherwise
        EDITOR = "nvim";
        TERMINAL = "ghostty"; # Default terminal for apps that spawn $TERMINAL.
      };

      home.pointerCursor = {
        gtk.enable = true; # Ensure Wayland clients pick up the cursor theme.
        package = pkgs.apple-cursor;
        name = "macOS";
        size = 22;
      };

      programs.alacritty = {
        enable = true;
        settings = {
          bell.command = {
            program = "${pkgs.pipewire}/bin/pw-play";
            args = [ "${macOSTerminalBell}" ];
          };
          window = {
            blur = false;
            decorations = "none";
          };
        };
      };
      programs.bat.enable = true;
      programs.eza.enable = true;
      programs.eza.enableZshIntegration = true;
      programs.firefox = {
        enable = true;
        # Use Firefox 162 from nixos-26.05 for the AMD map OOM fix (Mozilla
        # bug 2076013). Prefer the system package once its pin catches up.
        package = if pkgs.lib.versionOlder pkgs.firefox.version "162.0" then
          (import (builtins.fetchTarball {
            url = "https://github.com/NixOS/nixpkgs/archive/d80303f81960ce9fb2a936d5346dc2d84b847b6f.tar.gz";
            sha256 = "0szvswr9q98a1ia1nsjb7jwxlh6bq5r05qc2x9mvjx6hp8swm9x8";
          }) { inherit (pkgs.stdenv.hostPlatform) system; }).firefox
        else pkgs.firefox;
        # Keep the legacy path; migrating would require moving ~/.mozilla/firefox.
        configPath = ".mozilla/firefox";
        # Use the fixed `default` path (not a host-specific random name like
        # `unf7mjew.default`) so this profile config is portable across hosts.
        # NOTE: home-manager does NOT migrate an existing profile here -- it just
        # writes profiles.ini + declarative bits into ~/.mozilla/firefox/default.
        # On each host with a pre-existing Firefox profile, you must manually
        # `mv ~/.mozilla/firefox/<random>.default ~/.mozilla/firefox/default`
        # (with Firefox closed) once, or that host gets a blank profile.
        profiles.default.isDefault = true;
      };
      stylix.targets.firefox.profileNames = [ "default" ];
      programs.fish = {
        enable = true;
        inherit shellAliases;
      };

      programs.noctalia = {
        enable = true;
        # Runtime-only backport of https://github.com/noctalia-dev/noctalia/pull/4365.
        # Wait for an active session before claiming the reader and retry transient
        # denials. Remove both patches once the pinned release includes the fix.
        package = let
          fingerprintPatch = rev: hash: pkgs.fetchpatch2 {
            url = "https://github.com/noctalia-dev/noctalia/commit/${rev}.patch";
            inherit hash;
            includes = [
              "src/auth/fingerprint_authenticator.cpp"
              "src/auth/fingerprint_authenticator.h"
            ];
          };
        in noctalia.package.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            (fingerprintPatch "9a84476906165208286399a85fe62d802d47da1a" "sha256-WRlFTZz66eGEndLifkUUBmiOrQHeJIS/qhEzMquLqcg=")
            (fingerprintPatch "318760bcb00c6b555f9987adab0b7f68815fe52c" "sha256-IP9FxaRmk2WwHGe8kypHdad61zIv1jLD7piAUYyBHLM=")
          ];
        });
        systemd.enable = true;
        settings = ../.config/noctalia/config.toml;
      };
      # Retain containment after upgrading to v5. The native v5 runtime
      # should use substantially less memory than the old Quickshell service.
      systemd.user.services.noctalia.Service = {
        MemoryHigh = "1536M";
        MemoryMax = "2G";
        MemorySwapMax = "512M";
      };

      # programs.fuzzel.enable = true;
      programs.fzf.enable = true;
      programs.fzf.enableZshIntegration = true;
      programs.gh.enable = true;
      programs.ghostty = {
        enable = true;
        # Backport horizontal scroll passthrough until Ghostty 1.4.0.
        # https://github.com/ghostty-org/ghostty/pull/12659
        package = pkgs.ghostty.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            (pkgs.fetchpatch2 {
              url = "https://github.com/ghostty-org/ghostty/commit/5ea45919d7090a1fd3f77fe75eaddd97fd54f3bd.patch";
              hash = "sha256-8HC1xaz4TiasahetLtNTlRSTKPHAVqMNLTBIDTBcFKM=";
            })
          ];
        });
        enableZshIntegration = true;
        systemd.enable = true;
        settings = {
          # Reuse a warm process, even after its last window is closed.
          gtk-single-instance = true;
          quit-after-last-window-closed = false;
          # Send horizontal trackpad scrolling to terminal apps such as Hunk.
          gtk-horizontal-tab-scroll = false;
          # Touchpad at 30% speed; mouse wheel at one tenth speed.
          mouse-scroll-multiplier = "precision:0.3,discrete:0.3";
        };
      };
      # Home Manager installs Ghostty's upstream unit but doesn't enable it.
      # Start the headless single-instance process with the graphical session.
      xdg.configFile."systemd/user/graphical-session.target.wants/app-com.mitchellh.ghostty.service".source =
        config.xdg.configFile."systemd/user/app-com.mitchellh.ghostty.service".source;

      programs.git = {
        enable = true;
        # gitFull builds git-send-email with the SMTP/TLS Perl modules
        # (IO::Socket::SSL, Authen::SASL) that plain pkgs.git omits.
        package = pkgs.gitFull;
        # Deliberately not `hunk pager`: a diff piped through the pager has no
        # reachable source, so collapsed unchanged-context gaps cannot expand.
        # Use `hunk diff`/`hunk show` for reviews instead.
        settings.user.email = "skainsworth@gmail.com";
        settings.user.name = "Samuel Ainsworth";
        # Outgoing mail for `git send-email` (e.g. kernel patches). The SMTP
        # password is deliberately not stored here -- git prompts for it (use a
        # Gmail App Password). https://myaccount.google.com/apppasswords
        settings.sendemail = {
          smtpServer = "smtp.gmail.com";
          smtpServerPort = 587;
          smtpEncryption = "tls";
          smtpUser = "skainsworth@gmail.com";
        };
      };
      programs.btop.enable = true;
      programs.htop.enable = true;
      programs.jujutsu = {
        enable = true;
        package = jujutsuPackage;
        settings.revsets.log = "trunk() | (trunk()..@) | descendants(@, 5)";
        settings.ui.default-command = "log";
        # Deliberately do not set `ui.pager = [ "hunk" "pager" ]` (nor the
        # `ui.diff-formatter = ":git"` that existed only to feed it). `hunk pager`
        # receives an anonymous patch on stdin, so it cannot reload full file
        # source and collapsed unchanged-context gaps are not expandable.
        # Review with `hunk show` (alias `hs`) or `hunk diff` instead; those use
        # the jj adapter, resolve exact commit endpoints, and support expanding
        # gaps with `e`.
        settings.user = {
          name = "Samuel Ainsworth";
          email = "skainsworth@gmail.com";
        };
      };
      programs.neovim.enable = true;
      programs.neovim.withRuby = false;
      programs.neovim.withPython3 = false;
      # programs.obsidian.enable = true; # This will eventually work but the commit hasn't hit the release yet.
      programs.ripgrep.enable = true;
      programs.starship = {
        enable = true;
        settings.custom.kernel_mismatch = {
          command = "echo '⚠ kernel mismatch - hibernate disabled'";
          when = ''test "$(${pkgs.coreutils}/bin/readlink -f /run/booted-system/kernel)" != "$(${pkgs.coreutils}/bin/readlink -f /run/current-system/kernel)"'';
          format = "[$output]($style) ";
          style = "bold yellow";
        };
      };
      # programs.swaylock.enable = true;
      # programs.swaylock.package = pkgs.swaylock-effects;
      programs.tmux = {
        enable = true;
        prefix = "C-a";
        # Preserve modified Enter keys for applications such as Pi.
        # Negotiate client input with Kitty flag 1 (requires Alacritty >= 0.16).
        # Higher flags introduce colon fields that tmux cannot decode.
        # Client negotiation is separate from the application-facing output format.
        extraConfig = ''
          set -s extended-keys on
          set -s extended-keys-format csi-u
          set -as terminal-overrides ',alacritty:Eneks=\E[=1u:Dseks=\E[=0u'

          # Enable mouse mode for scrolling and automatic copy mode entry
          set -g mouse on

          # Navigate through windows with Ctrl-PageDown and Ctrl-PageUp
          bind-key -n C-PageDown next-window
          bind-key -n C-PageUp previous-window

          # Open splits in the current pane's working directory
          bind-key '"' split-window -v -c '#{pane_current_path}'
          bind-key % split-window -h -c '#{pane_current_path}'

          # Show compact per-window Codex state indicators:
          # green dot = working, cyan ? = waiting for prompt, yellow ! = waiting for approval.
          set -g status-interval 2
          set -g window-status-format "#I:#W#{?window_flags,#{window_flags}, }#(${tmuxAgentStatus}/bin/tmux-agent-status #{pane_id})  "
          set -g window-status-current-format "#I:#W#{?window_flags,#{window_flags}, }#(${tmuxAgentStatus}/bin/tmux-agent-status #{pane_id})  "
        '';
      };

      programs.vicinae = {
        enable = true;
        systemd.enable = true;
      };
      stylix.targets.vicinae.enable = false;
      # Install a small local extension instead of relying on fallback
      # shortcuts, which always see the full root query and compete with other
      # fallback commands like Google search.
      home.file.".local/share/vicinae/extensions/ai-prefixes/package.json".source =
        ../.config/vicinae/extensions/ai-prefixes/package.json;
      home.file.".local/share/vicinae/extensions/ai-prefixes/ask.js".source =
        ../.config/vicinae/extensions/ai-prefixes/ask.js;
      home.file.".local/share/vicinae/extensions/ai-prefixes/chatgpt.js".source =
        ../.config/vicinae/extensions/ai-prefixes/chatgpt.js;
      home.file.".local/share/vicinae/extensions/ai-prefixes/gemini.js".source =
        ../.config/vicinae/extensions/ai-prefixes/gemini.js;
      # Keep the `cl` alias declarative without taking ownership of the main
      # GUI-managed Vicinae settings file.
      home.file.".config/vicinae/overrides/ai-prefixes.jsonc".source =
        ../.config/vicinae/overrides/ai-prefixes.jsonc;
      systemd.user.services.vicinae.Service.Environment = [
        "VICINAE_OVERRIDES=${config.home.homeDirectory}/.config/vicinae/overrides/ai-prefixes.jsonc"
      ];

      # Feedback sound referenced by .config/niri/config.kdl:419–420:
      # Shift+XF86AudioRaiseVolume and Shift+XF86AudioLowerVolume both play
      # ~/.local/share/sounds/volume_beep.aif. Install it on every host.
      home.file.".local/share/sounds/volume_beep.aif".source = ../sounds/volume_beep.aif;

      programs.wezterm.enable = true;
      programs.yazi.enable = true;
      programs.yazi.shellWrapperName = "y";
      programs.zoxide.enable = true;
      programs.zsh = {
        enable = true;
        inherit shellAliases;
        autosuggestion.enable = true;
        syntaxHighlighting.enable = true;
        history = {
          expireDuplicatesFirst = true;
          extended = true;
          ignoreDups = true;
          ignoreSpace = true;
          share = true;
        };
      };

      # Default terminal per the xdg-terminal-exec spec (the modern replacement
      # for the $TERMINAL convention); used by compliant launchers and by
      # desktop entries with Terminal=true, e.g. the gurk entry above.
      xdg.terminal-exec = {
        enable = true;
        settings.default = [ "com.mitchellh.ghostty.desktop" ];
      };

      xdg.mimeApps.enable = true;
      # .md resolves to text/markdown, but Apostrophe's desktop entry only
      # declares the legacy text/x-markdown and vscode's declares no MimeType=
      # at all, so associate both explicitly or neither is offered for .md.
      # Reported upstream: https://gitlab.gnome.org/World/apostrophe/-/issues/681
      # Filed as an issue rather than an MR pending
      # https://gitlab.gnome.org/Infrastructure/Infrastructure/-/issues/2368
      xdg.mimeApps.associations.added = {
        "text/markdown" = [
          "org.gnome.gitlab.somas.Apostrophe.desktop"
          "code.desktop"
        ];
        "text/x-markdown" = [
          "org.gnome.gitlab.somas.Apostrophe.desktop"
          "code.desktop"
        ];
      };
      xdg.mimeApps.defaultApplications = {
        "text/markdown" = "org.gnome.gitlab.somas.Apostrophe.desktop";
        "text/x-markdown" = "org.gnome.gitlab.somas.Apostrophe.desktop";
        "text/html" = "app.zen_browser.zen.desktop";
        "x-scheme-handler/http" = "app.zen_browser.zen.desktop";
        "x-scheme-handler/https" = "app.zen_browser.zen.desktop";
        "x-scheme-handler/about" = "app.zen_browser.zen.desktop";
        "x-scheme-handler/unknown" = "app.zen_browser.zen.desktop";
        "x-scheme-handler/sgnl" = "signal.desktop";
        "x-scheme-handler/signalcaptcha" = "signal.desktop";
      };

      services.swayosd.enable = true;
      # Available on master but not yet on release-25.05 branch as of 2025-08-23.
      # services.walker.enable = true;

      # The state version is required and should stay at the version you
      # originally installed.
      home.stateVersion = "24.11";
    };

  # Enable the OpenSSH daemon.
  services.openssh = {
    enable = true;
    # Generate a separate hybrid key locally on each host. Keep existing host
    # identities available until clients have verified and pinned the new key.
    hostKeys = [
      { type = "mldsa44-ed25519"; path = "/etc/ssh/ssh_host_mldsa44_ed25519_key"; }
      { type = "rsa"; bits = 4096; path = "/etc/ssh/ssh_host_rsa_key"; }
      { type = "ed25519"; path = "/etc/ssh/ssh_host_ed25519_key"; }
    ];
    settings = {
      KexAlgorithms = pqKexAlgorithms;
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It‘s perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "24.11"; # Did you read the comment?
}
