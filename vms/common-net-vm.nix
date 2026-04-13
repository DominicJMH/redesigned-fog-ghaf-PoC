# Shared net-vm base configuration (VM factoring strategy)
#
# In real fog-ghaf, all 6 hardware targets define nearly identical net-vm
# extraModules. The only difference is the NIC match rule (vendor:device ID)
# and v3m/v3x adding a second NIC.
#
# This module contains everything shared. Per-target NIC config is layered
# on top via net-vm-variants/*.nix.
#
# Shared across all 6 targets:
#   - systemd.network.links."10-ethint0" MTU config
#   - systemd.network.networks."40-wiredinternet" (RequiredForOnline, MulticastDNS)
#   - microvm.shares virtiofs mount (simulated as bind mount)
#   - Common packages (jq, nftables)
#
{ lib, pkgs, ... }: {
  networking.hostName = "net-vm";

  # ── Internal interface MTU (shared across all targets) ────────────────
  networking.useNetworkd = true;
  systemd.network.links."10-ethint0" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "ethint0";
    extraConfig = "MTUBytes=1372";
  };

  # ── Wiredinternet network config (shared across all targets) ──────────
  # The link rule (80-wiredinternet) differs per target — see net-vm-variants/
  systemd.network.networks."40-wiredinternet" = {
    matchConfig.Name = "wiredinternet";
    linkConfig.RequiredForOnline = "no";
    networkConfig = {
      MulticastDNS = true;
    };
  };

  # ── Virtiofs share (shared across all targets) ────────────────────────
  # Real: microvm.shares with virtiofs proto
  # Simulated: directory + marker
  systemd.tmpfiles.rules = [
    "d /var/common/netvm-data 0755 root root -"
  ];
  environment.etc."netvm-share-info".text = ''
    Simulated virtiofs share:
      source: /var/lib/foghyper/component-data/net-vm (on host)
      mountPoint: /var/common/netvm-data (in net-vm)
      tag: common_share_netvm
      proto: virtiofs
  '';

  # ── Common packages ───────────────────────────────────────────────────
  environment.systemPackages = with pkgs; [
    jq
    nftables
    iproute2
    ethtool
  ];

  # ── Marker file ───────────────────────────────────────────────────────
  environment.etc."net-vm-info".text = ''
    VM: net-vm (shared base — per-target NIC config layered on top)
    Strategy: 2 (Factor Out VMs)

    Shared config (identical across all 6 hardware targets):
      - ethint0 MTU: 1372
      - wiredinternet network: RequiredForOnline=no, MulticastDNS=true
      - virtiofs share: /var/common/netvm-data
      - Packages: jq, nftables, iproute2, ethtool

    Per-target delta (from net-vm-variants/*.nix):
      - systemd.network.links."80-wiredinternet" matchConfig (NIC vendor:device)
      - v3m/v3x: additional "81-wiredinternet2" link + network config
  '';

  # ── Minimal system config (required for NixOS eval) ───────────────────
  networking.firewall.enable = false;
  networking.useDHCP = false;
  services.openssh.enable = true;
  users.users.root.initialHashedPassword = "";

  # Boot/filesystem (required for NixOS to evaluate as a complete system)
  boot.loader.grub.enable = false;
  boot.loader.systemd-boot.enable = true;
  fileSystems."/" = {
    device = "/dev/vda1";
    fsType = "ext4";
  };

  system.stateVersion = "24.11";
}
