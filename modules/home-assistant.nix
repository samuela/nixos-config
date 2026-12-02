# Native Home Assistant; imported only by luminous-lemon.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  stateDir = config.services.home-assistant.configDir;
  backupDir = "${stateDir}/backups";
in
{
  services.home-assistant = {
    enable = true;
    configDir = "/var/lib/hass";
    # androidtv_remote kept the TV on its stale address after a DHCP change:
    # zeroconf still listed the cached old address next to the new one. Follow
    # the TV once its pairing certificate's MAC proves the new address is it.
    # https://github.com/home-assistant/core/pull/195935 (draft); remove once a
    # release includes it. Its tests target dev, so only the fix is applied.
    # Keep the module default's doInstallCheck = false; Core's own suite
    # doesn't cover the one integration this patch touches.
    package = pkgs.home-assistant.overrideAttrs (old: {
      doInstallCheck = false;
      patches = old.patches ++ [
        (pkgs.fetchpatch {
          url = "https://github.com/home-assistant/core/commit/3e6d591d2489d260ef4475beea66ae3260cd3a0e.patch";
          hash = "sha256-P8FxPOso1t+4cvmoqma7TFQdQzOQqUpZ9lbnKT3ghy8=";
          includes = [ "homeassistant/components/androidtv_remote/config_flow.py" ];
        })
      ];
    });
    # Keep the frontend private to the tailnet; no blanket LAN/public opening.
    openFirewall = false;
    openFirewallForComponents = false;
    extraComponents = [
      "default_config"
      "met" # Used during onboarding.
      "alexa_devices"
      "tplink"
      "yeelight"
      "homekit_controller"
      "androidtv_remote" # The Google TV, paired with a PIN it shows.
    ];
    customComponents = [ (pkgs.callPackage ../nix/dreame-vacuum.nix { }) ];
    # Accounts, integration credentials and dashboards live in runtime .storage,
    # not the Nix store. Keep UI-authored automations/scripts/scenes writable too.
    config = {
      default_config = { };
      # Serve connects over IPv4 loopback, not from a tailnet/LAN address.
      http = {
        use_x_forwarded_for = true;
        trusted_proxies = [ "127.0.0.1" ];
      };
      automation = "!include automations.yaml";
      script = "!include scripts.yaml";
      scene = "!include scenes.yaml";
    };
  };

  # Reapply the scoped route on boot and whenever this unit changes. Tagging,
  # grants and svc:ha must be set up by an admin first. Serve also persists the
  # route in tailscaled's state; never reset unrelated routes when stopping.
  systemd.services.home-assistant-tailscale = {
    description = "Publish Home Assistant as Tailscale Service ha (admin setup required)";
    wantedBy = [ "multi-user.target" ];
    requires = [ "tailscaled.service" ];
    wants = [ "home-assistant.service" ];
    after = [
      "tailscaled.service"
      "home-assistant.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      Restart = "on-failure";
      RestartSec = 10;
      ExecStart = "${lib.getExe config.services.tailscale.package} serve --service=svc:ha --http=80 127.0.0.1:8123";
    };
  };

  # Retain the direct tailnet fallback until Service access is verified.
  networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = [
    8123
  ];

  # TP-Link devices answer tplink's discovery broadcast from UDP 9999 (20002 on
  # newer models). Conntrack can't tie a reply to a broadcast, so the firewall
  # dropped them and HA kept polling a re-plugged device's old DHCP address;
  # accepting them lets HA follow the device to its new one.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p udp -m multiport --sports 9999,20002 -j nixos-fw-accept
  '';

  # Seed only missing files, never overwrite UI edits. Create the archive path
  # before restic can run, including before Home Assistant's first startup.
  systemd.tmpfiles.rules = [
    "d ${stateDir} 0700 hass hass - -"
    "d ${backupDir} 0700 hass hass - -"
    "f ${stateDir}/automations.yaml 0600 hass hass - []"
    "f ${stateDir}/scripts.yaml 0600 hass hass - {}"
    "f ${stateDir}/scenes.yaml 0600 hass hass - []"
  ];

  # Trust skainswo as the HA account without broadening root command access.
  security.sudo.extraRules = [
    {
      users = [ "skainswo" ];
      runAs = "hass";
      commands = [
        {
          command = "ALL";
          options = [ "NOPASSWD" ];
        }
      ];
    }
    {
      users = [ "skainswo" ];
      runAs = "root";
      commands = [
        {
          command = "/run/current-system/sw/bin/systemctl restart home-assistant.service";
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # Back up HA-created archives, NOT a live SQLite database or runtime .storage.
  # Archive creation/scheduling and recovery-key custody require UI onboarding.
  services.restic.backups.${config.networking.hostName}.paths =
    lib.mkIf config.services.resticBackup.enable
      [ backupDir ];
}
