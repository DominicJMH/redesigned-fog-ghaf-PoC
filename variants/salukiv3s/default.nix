# Saluki v3s variant
#
# Hardware: Nvidia Jetson Orin NX on Saluki v3s carrier board
# Camera:   Allied Vision Alvium via GMSL2 deserializer
# Switch:   Microchip KSZ9477 managed ethernet switch (I2C at 0x5f)
# NICs:     1 x Realtek RTL8168
# DT:       salukiv3s-overlay.dts (301 lines: tachometer, ADC, IMU, USB, GPIO)
# Kernel:   Needs PCF85263 RTC + ADS1015 ADC + ICM42600 IMU → in unified kernel
#           See kernel/patches/saluki-kernel-changes.patch (shared with v3m)
#
# Key hardware on the I2C/SPI buses (visible in the DTS):
#   I2C: hd3ss3220 USB mux, ADS1015 ADC x2 (0x48, 0x49), PCAL6416 GPIO expander
#   SPI: ICM42602 IMU (invensense), SPI-NOR flash
#   Other: tachometer (pulse-per-rev=2), power button gpio-key
#
{ lib, pkgs, ... }: {

  imports = [
    ../../peripherals/camera-gmsl2.nix
    ../../peripherals/ethernet-switch.nix
  ];

  networking.hostName = lib.mkForce "salukiv3s-test";

  # ── Kernel patches (reference) ─────────────────────────────────
  # On real Jetson hardware, the kernel patch would be applied per-variant:
  #
  #   boot.kernelPatches = [{
  #     name = "Salukiv3s kernel patches";
  #     patch = {
  #       "36.4.3" = ./patches/salukiv3s-kernel-changes.patch;
  #       "36.4.4" = ./patches/salukiv3s-kernel-changes.patch;
  #     }."${pkgs.nvidia-jetpack.l4tMajorMinorPatchVersion}";
  #   }];
  #
  # With the unified kernel strategy, this patch moves to the base system
  # (kernel/unified.nix) and is applied ONCE for all variants.
  # The patch is at kernel/patches/saluki-kernel-changes.patch (one copy,
  # not duplicated per-variant as in current fog-ghaf).

  # ── Device tree overlay (reference) ─────────────────────────────
  # On real Jetson hardware:
  #
  #   hardware.deviceTree.overlays = [{
  #     name = "Salukiv3s overlays";
  #     dtsFile = ./salukiv3s-overlay.dts;
  #   }];

  # ── Variant identity ────────────────────────────────────────────
  boot.kernelParams = [ "variant=salukiv3s" ];

  environment.etc."variant-info".text = ''
    Active variant: salukiv3s
    Camera: gmsl2-alvium
    NICs: 1 (Realtek RTL8168)
    Ethernet-switch: microchip KSZ9477
    Kernel patches: none (PCF85263+ADS1015+ICM42600 in unified kernel)
    DT overlay: salukiv3s-overlay.dts (co-located)
  '';

  # ── NIC configuration ───────────────────────────────────────────
  # Single Realtek NIC (same as v3, but v3s also has an ethernet switch)
  systemd.network.links."80-wiredinternet" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet";
    linkConfig.MTUBytes = "1372";
  };
}
