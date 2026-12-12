# Deterministic A/B using real fprintd, real polkit and a recording (never
# authenticating) agent. The policy and virtual reader exist only inside VMs.
# Run: nix-build tests/fprintd-agent.nix --no-out-link --option builders ''
let
  pin = import ../nix/pinned-nixpkgs-path.nix;
  host = import (pin + "/nixos/lib/eval-config.nix") {
    modules = [ ../hosts/tropical-turnip/configuration.nix ];
  };
  inherit (host) pkgs;
  patched = host.config.services.fprintd.package;
  python = pkgs.python3.withPackages (p: [ p.pygobject3 ]);
  node = package: {
    services.fprintd = { enable = true; inherit package; };
    security.polkit.enable = true;
    # Force the otherwise transient decision at Claim time: verify unavailable,
    # enroll requires authentication. No subject is granted any permission here.
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if (subject.user !== 'tester') return;
        if (action.id === 'net.reactivated.fprint.device.verify') return polkit.Result.NO;
        if (action.id === 'net.reactivated.fprint.device.enroll') return polkit.Result.AUTH_SELF;
      });
    '';
    users.users.tester.isNormalUser = true;
    environment.etc."fprint-agent-test-vm".text = "disposable test guest\n";
    systemd.services.fprintd.environment = {
      FP_DRIVERS_ALLOWLIST = "virtual_image";
      FP_VIRTUAL_IMAGE = "/tmp/test-reader.sock";
    };
  };
in
assert patched.drvPath != pkgs.fprintd.drvPath;
pkgs.testers.runNixOSTest {
  name = "fprintd-enrollment-agent-ab";
  nodes.baseline = node pkgs.fprintd;
  nodes.fixed = node patched;
  testScript = ''
    for guest, expected in [(baseline, 1), (fixed, 0)]:
        guest.start()
        guest.wait_for_unit("multi-user.target")
        cli = "runuser -u tester -- ${python}/bin/python3 ${./check_fprintd_agent.py}"
        for mode, count in [("noninteractive", expected), ("interactive", 1)]:
            with subtest(f"{guest.name}: {mode} Claim sends {count} enrollment challenges"):
                print(guest.succeed(f"{cli} {mode} {count}"))
        guest.shutdown()
  '';
}
