# Keep the local observer's stricter delivery evidence and unrelated reload diagnostics
# separate from the public, per-submission notification API.
{ pi }:
let
  guard = ./allegra-queue-v1-compat.patch;
  reload = ./allegra-reload-provenance.patch;
in
assert pi.drvPath == "/nix/store/9l1d6s7mshmdyqkchal8y69dhjbafjj7-pi-coding-agent-1.10.0.drv";
assert builtins.hashFile "sha256" guard == "a00c293a438c9714c59441d2026809963d765b5f0cba98255eb6d8e8b78b0e09";
assert builtins.hashFile "sha256" reload == "f70075a5dd95c14b9b4289cb7c398655320f79f59d01b2851009dd452ba6678a";
[ guard reload ]
