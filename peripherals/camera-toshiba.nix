# Toshiba + Alvium camera peripheral (direct connection, no deserializer)
#
# Used by: salukiv3
#
# In production (fog-ghaf modules/camera/camera-toshiba-alvium.nix):
#   - Device tree overlay: tegra234-p3767-camera-p3768-avt-tc358743.dts
#   - Patches nvidia-oot-modules with toshiba-alvium-driver.patch
#   - Uses mkForce to override base nvidia-oot-modules from jetpack-nixos
#
# In this PoC: marker only (no ARM64 hardware or nvidia-oot-modules).
# Variants import this file directly — no mkEnableOption/mkIf needed
# because the specialisation mechanism handles variant selection.
#
{ pkgs, ... }: {
  environment.systemPackages = [ pkgs.usbutils ]; # stand-in for v4l-utils
  environment.etc."camera-info".text = ''
    Camera: toshiba-alvium (Toshiba TC358743 + Allied Vision Alvium)
    Connection: direct (no deserializer)
    Production: DT overlay + patched nvidia-oot-modules
  '';
}
