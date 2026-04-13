# Mock Saluki v3 specialisation
# Real v3: no kernel patches, toshiba-alvium camera, single Realtek NIC, DT overlay only
#
# NOTE: No boot.kernelPatches here — the unified kernel in the
# base system already includes all drivers. This specialisation only overrides
# userspace config (hostname, NIC naming, device tree selection).
{ lib, pkgs, ... }: {
  networking.hostName = lib.mkForce "salukiv3-test";

  # Marker file identifying the active variant
  environment.etc."variant-info".text = ''
    Active variant: salukiv3
    Camera: toshiba-alvium
    NICs: 1 (Realtek RTL8168)
    Kernel patches: none (uses unified kernel from base)
  '';

  # Boot params for identification (does NOT trigger kernel rebuild)
  boot.kernelParams = [ "variant=salukiv3" ];

  # Simulate toshiba camera driver being loaded
  environment.systemPackages = [ pkgs.usbutils ]; # stand-in for camera tooling

  # Single NIC link config (simulates Realtek RTL8168 passthrough to net-vm)
  systemd.network.links."80-wiredinternet" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet";
    linkConfig.MTUBytes = "1372";
  };
}
