# Mock Saluki v3m specialisation
# Real v3m: kernel patches, dual NIC (PCI 0007:01:00.0 + 0008:01:00.0), gmsl2 camera
#
# NOTE: No boot.kernelPatches here — the unified kernel already includes
# PCF85263 RTC, ADS1015, and ICM42600 drivers. This specialisation only
# changes userspace config (notably the dual-NIC link rules).
{ lib, pkgs, ... }: {
  networking.hostName = lib.mkForce "salukiv3m-test";

  # Marker file identifying the active variant
  environment.etc."variant-info".text = ''
    Active variant: salukiv3m
    Camera: gmsl2-alvium
    NICs: 2 (dual Realtek, PCI 0007+0008)
    Kernel patches: none (PCF85263+ADS1015+ICM42600 in unified kernel)
  '';

  # Boot params for identification (does NOT trigger kernel rebuild)
  boot.kernelParams = [ "variant=salukiv3m" ];

  # Simulate gmsl2 camera tooling
  environment.systemPackages = [ pkgs.usbutils ];

  # Dual NIC link config (v3m has two PCI-passthrough NICs)
  systemd.network.links."80-wiredinternet" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet";
    linkConfig.MTUBytes = "1372";
  };

  # Second NIC (unique to v3m)
  systemd.network.links."81-wiredinternet2" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet2";
    linkConfig.MTUBytes = "1372";
  };
}
