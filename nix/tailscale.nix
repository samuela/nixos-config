# Use the upstream stable build until the system nixpkgs pin includes hybrid
# WireGuard handshakes. Both managed hosts are x86_64-linux.
{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  installShellFiles,
  getent,
  iproute2,
  iptables,
  shadow,
  procps,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "tailscale";
  version = "1.106.3";
  src = fetchurl {
    url = "https://pkgs.tailscale.com/stable/tailscale_${finalAttrs.version}_amd64.tgz";
    hash = "sha256-rFRIpFSYjSRjrKRna6kKkw1MgQFpwf1pHCDARmkkNeI=";
  };
  nativeBuildInputs = [ makeWrapper installShellFiles ];
  dontBuild = true;
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 -t "$out/bin" tailscale tailscaled
    wrapProgram "$out/bin/tailscaled" \
      --prefix PATH : ${lib.makeBinPath [ getent iproute2 iptables shadow ]} \
      --suffix PATH : ${lib.makeBinPath [ procps ]}
    substituteInPlace systemd/tailscaled.service \
      --replace-fail /usr/sbin/tailscaled "$out/bin/tailscaled" \
      --replace-fail 'EnvironmentFile=/etc/default/tailscaled' '# Environment provided by NixOS'
    install -Dm444 -t "$out/lib/systemd/system" systemd/tailscaled.service
    installShellCompletion --cmd tailscale \
      --bash <("$out/bin/tailscale" completion bash) \
      --fish <("$out/bin/tailscale" completion fish) \
      --zsh <("$out/bin/tailscale" completion zsh)
    runHook postInstall
  '';
  meta = {
    mainProgram = "tailscale";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
