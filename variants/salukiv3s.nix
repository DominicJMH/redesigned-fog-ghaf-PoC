# Mock Saluki v3s specialisation
# Real v3s: kernel patches (NIC driver), gmsl2 camera, ethernet-switch, single Realtek NIC
#
# NOTE: No boot.kernelPatches here — the unified kernel already includes
# PCF85263 RTC, ADS1015, and ICM42600 drivers. This specialisation only
# changes userspace config.
{ lib, pkgs, ... }: {
  networking.hostName = lib.mkForce "salukiv3s-test";

  # Marker file identifying the active variant
  environment.etc."variant-info".text = ''
    Active variant: salukiv3s
    Camera: gmsl2-alvium
    NICs: 1 (Realtek RTL8168)
    Ethernet-switch: microchip
    Kernel patches: none (PCF85263+ADS1015+ICM42600 in unified kernel)
  '';

  # Boot params for identification (does NOT trigger kernel rebuild)
  boot.kernelParams = [ "variant=salukiv3s" ];

  # Simulate gmsl2 camera + ethernet switch tooling
  environment.systemPackages = with pkgs; [
    usbutils    # stand-in for camera tooling
    ethtool     # stand-in for ethernet-switch config
  ];

  # Single NIC link config (same Realtek as v3 but v3s has ethernet switch)
  systemd.network.links."80-wiredinternet" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet";
    linkConfig.MTUBytes = "1372";
  };
}
