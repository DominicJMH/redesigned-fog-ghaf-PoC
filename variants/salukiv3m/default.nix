# Saluki v3m variant
#
# Hardware: Nvidia Jetson Orin NX on Saluki v3m carrier board
# Camera:   Allied Vision Alvium via GMSL2 deserializer
# NICs:     2 x (PCI 0007:01:00.0 + 0008:01:00.0), both passthrough to net-vm
# DT:       salukiv3m-overlay.dts (300 lines: similar to v3s)
#           salukiv3m-pci-passthrough.dts (IOMMU isolation for dual NIC passthrough)
# Kernel:   Needs PCF85263 RTC + ADS1015 ADC + ICM42600 IMU → in unified kernel
#           Uses the SAME patch as v3s (byte-for-byte identical!)
#           See kernel/patches/saluki-kernel-changes.patch (stored ONCE)
#
# This is the most complex variant — dual NIC with PCI device passthrough
# and a separate device tree overlay for IOMMU group isolation.
#
{ lib, pkgs, ... }: {

  imports = [
    ../../peripherals/camera-gmsl2.nix
  ];

  networking.hostName = lib.mkForce "salukiv3m-test";

  # ── Kernel patches (reference) ─────────────────────────────────
  # Same patch as v3s. In current fog-ghaf this is stored at BOTH:
  #   modules/saluki/v3s/patches/salukiv3s-kernel-changes.patch
  #   modules/saluki/v3m/patches/salukiv3m-kernel-changes.patch
  # Nix sees different store paths → builds two identical kernels.
  #
  # With unified kernel: ONE copy at kernel/patches/saluki-kernel-changes.patch,
  # applied in the base system. Zero duplication.

  # ── Device tree overlays (reference) ────────────────────────────
  # v3m needs TWO overlays:
  #
  #   hardware.deviceTree.overlays = [
  #     {
  #       name = "Salukiv3m overlays";
  #       dtsFile = ./salukiv3m-overlay.dts;
  #     }
  #     {
  #       name = "Salukiv3m net-vm ethernet passthrough";
  #       dtsFile = ./salukiv3m-pci-passthrough.dts;
  #     }
  #   ];
  #
  # The PCI passthrough overlay isolates the PCIe controller from the
  # IOMMU group so only the NIC endpoint is assigned to the net-vm.

  # ── PCI device passthrough (reference) ──────────────────────────
  # In production, a systemd service waits for both PCI devices to appear
  # before the net-vm starts, then passes them through to the microvm:
  #
  #   systemd.services."microvm-pci-devices@net-vm".serviceConfig.ExecStartPre = ...
  #     wait for 0007:01:00.0 and 0008:01:00.0
  #
  #   ghaf.virtualization.microvm.netvm.extraModules = lib.mkAfter [{
  #     microvm.devices = lib.mkForce [
  #       { bus = "pci"; path = "0007:01:00.0"; }
  #       { bus = "pci"; path = "0008:01:00.0"; }
  #     ];
  #   }];

  # ── Variant identity ────────────────────────────────────────────
  boot.kernelParams = [ "variant=salukiv3m" ];

  environment.etc."variant-info".text = ''
    Active variant: salukiv3m
    Camera: gmsl2-alvium
    NICs: 2 (dual Realtek, PCI 0007+0008)
    Kernel patches: none (PCF85263+ADS1015+ICM42600 in unified kernel)
    DT overlays: salukiv3m-overlay.dts + salukiv3m-pci-passthrough.dts (co-located)
  '';

  # ── Dual NIC configuration ──────────────────────────────────────
  # Primary NIC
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
