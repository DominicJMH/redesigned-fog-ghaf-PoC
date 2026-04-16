# GMSL2 Alvium camera peripheral (Allied Vision via GMSL2 deserializer)
#
# Used by: salukiv3s, salukiv3m
#
# In production (fog-ghaf modules/camera/camera-gmsl2-alvium.nix):
#   - Device tree overlay: tegra234-p3767-camera-p3768-avt-nx-setup1.dts
#     (conditionally applied per variant via lib.optionals)
#   - Patches nvidia-oot-modules with gmsl2-alvium-driver.patch
#   - Uses mkForce to override base nvidia-oot-modules from jetpack-nixos
#
# In this PoC: marker only (no ARM64 hardware or nvidia-oot-modules).
#
{ pkgs, ... }: {
  environment.systemPackages = [ pkgs.usbutils ]; # stand-in for v4l-utils
  environment.etc."camera-info".text = ''
    Camera: gmsl2-alvium (Allied Vision Alvium via GMSL2 deserializer)
    Connection: GMSL2 serializer/deserializer chain
    Production: DT overlay + patched nvidia-oot-modules
  '';
}
