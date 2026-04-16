# Saluki v3 variant
#
# Hardware: Nvidia Jetson Orin NX on Saluki v3 carrier board
# Camera:   Toshiba TC358743 + Allied Vision Alvium (direct, no deserializer)
# NICs:     1 x Realtek RTL8168
# DT:       salukiv3-gpio-keys.dts (gpio-keys input overlay, 32 lines)
# Kernel:   No variant-specific patches needed
#
# This is the simplest variant — only a device tree overlay for the
# power button, and a camera module. No kernel patches at all.
#
{ lib, pkgs, ... }: {

  imports = [
    ../../peripherals/camera-toshiba.nix
  ];

  networking.hostName = lib.mkForce "salukiv3-test";

  # ── Device tree overlay (reference) ─────────────────────────────
  # On real Jetson hardware, the DTS would be compiled and applied:
  #
  #   hardware.deviceTree.overlays = [{
  #     name = "Salukiv3 overlays";
  #     dtsFile = ./salukiv3-gpio-keys.dts;
  #   }];
  #
  # On x86_64 PoC this is a reference artifact only.

  # ── Variant identity ────────────────────────────────────────────
  boot.kernelParams = [ "variant=salukiv3" ];

  environment.etc."variant-info".text = ''
    Active variant: salukiv3
    Camera: toshiba-alvium
    NICs: 1 (Realtek RTL8168)
    Kernel patches: none (uses unified kernel from base)
    DT overlay: salukiv3-gpio-keys.dts (co-located)
  '';

  # ── NIC configuration ───────────────────────────────────────────
  # Single Realtek NIC passthrough to net-vm
  systemd.network.links."80-wiredinternet" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet";
    linkConfig.MTUBytes = "1372";
  };
}
