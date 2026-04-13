# Shared admin-vm configuration (VM factoring strategy)
#
# In real fog-ghaf, all 6 hardware targets define identical admin-vm
# extraModules. This module extracts that shared config so admin-vm
# is evaluated and built ONCE instead of 6 times.
#
# Real admin-vm config (identical across v3, v3s, v3m, v3x, agx, agx64):
#   - microvm.writableStoreOverlay = "/nix/.rw-store"
#   - networking.nat disabled with ethint0
#   - systemd.network.links."10-ethint0" (Name, MTU 1372, Multicast)
#
{ lib, pkgs, ... }: {
  networking.hostName = "admin-vm";

  # ── Simulated microvm writable store overlay ──────────────────────────
  # Real: microvm.writableStoreOverlay = "/nix/.rw-store";
  # Simulated: tmpfs overlay mount (demonstrates the concept)
  fileSystems."/nix/.rw-store" = {
    fsType = "tmpfs";
    options = [ "size=512M" "mode=0755" ];
  };

  # ── NAT disabled (admin-vm uses bridge networking) ────────────────────
  networking.nat = {
    enable = false;
    internalInterfaces = [ "ethint0" ];
  };

  # ── Internal network interface config ─────────────────────────────────
  # Identical across all 6 targets
  networking.useNetworkd = true;
  systemd.network.links."10-ethint0" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "ethint0";
    linkConfig.MTUBytes = "1372";
    extraConfig = ''
      Multicast = "yes"
    '';
  };

  # ── Marker file ───────────────────────────────────────────────────────
  environment.etc."admin-vm-info".text = ''
    VM: admin-vm (shared — built ONCE for all targets)
    Strategy: 2 (Factor Out VMs)

    Config (identical across all 6 hardware targets):
      - Writable store overlay at /nix/.rw-store
      - NAT disabled, internal interface: ethint0
      - ethint0 MTU: 1372, Multicast enabled
      - IP: 192.168.200.10 (set by host, not in this module)

    This VM does NOT vary per hardware target.
    Building it once saves 5 redundant evaluations + builds.
  '';

  # ── Minimal system config (required for NixOS eval) ───────────────────
  networking.firewall.enable = false;
  networking.useDHCP = false;
  services.openssh.enable = true;
  environment.systemPackages = with pkgs; [ htop ];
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
