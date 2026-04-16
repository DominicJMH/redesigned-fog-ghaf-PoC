# Microchip KSZ9477 managed ethernet switch peripheral
#
# Used by: salukiv3s
#
# In production (fog-ghaf modules/ethernet-switch/switch-microchip.nix):
#   - 3 kernel patches (all version-dispatched for L4T 36.4.3/36.4.4):
#     1. microchip-kernel-patch-dsa-disable (disables DSA)
#     2. microchip-kernel-patch-debug-errata (debug + errata fixes)
#     3. microchip-kernel-patch-port-sniffer-support (troubleshooting)
#   - Device tree overlay: tegra234-p3767-p3768-ksz9477s.dts
#     (I2C device at 0x5f with 7-port switch topology)
#
# In this PoC: marker only (no ARM64 hardware or Microchip driver).
#
{ pkgs, ... }: {
  environment.systemPackages = [ pkgs.ethtool ]; # stand-in for switch management
  environment.etc."ethernet-switch-info".text = ''
    Switch: Microchip KSZ9477 (7-port managed, I2C at 0x5f)
    Production: 3 kernel patches + DT overlay
    Patches: DSA disable, debug/errata, port sniffer
  '';
}
