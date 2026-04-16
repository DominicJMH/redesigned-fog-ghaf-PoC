# Unified Kernel Configuration
#
# All variant-specific drivers compiled into ONE kernel as modules (=m).
# Modules only load at runtime if matching hardware is present, so unused
# drivers have zero runtime cost. This eliminates per-variant kernel builds.
#
# REFERENCE ARTIFACT: see patches/saluki-kernel-changes.patch for the real
# ARM64 patch that this config replaces. In fog-ghaf, this identical patch
# is duplicated at two paths:
#
#   modules/saluki/v3s/patches/salukiv3s-kernel-changes.patch
#   modules/saluki/v3m/patches/salukiv3m-kernel-changes.patch
#
# Nix sees different store paths → builds two identical kernels.
# The unified approach stores it ONCE and applies it in the base system.
#
# FUNCTIONAL MECHANISM (x86_64 PoC): extraStructuredConfig with generic
# drivers that exist in the x86_64 kernel tree. On real Jetson hardware,
# the single patch file in patches/ would be used instead.
#
{ lib, pkgs, ... }: {

  boot.kernelPatches = [
    {
      name = "fog-unified-drivers";
      patch = null;
      extraStructuredConfig = with lib.kernel; {
        # Real: CONFIG_RTC_DRV_PCF85263=m (needed by v3s, v3m, v3x)
        RTC_DRV_DS1307 = module;

        # Real: CONFIG_TI_ADS1015=y (needed by v3s, v3m)
        TI_ADS1015 = module;

        # Real: CONFIG_INV_ICM42600_SPI=m (needed by v3s, v3m)
        INV_ICM42600 = module;
        INV_ICM42600_I2C = module;
      };
    }
  ];

  environment.etc."kernel-info".text = ''
    Kernel strategy: UNIFIED
    All variant drivers compiled into one kernel as modules.
    Variants share this kernel — no per-target kernel rebuilds.

    Included drivers (as modules):
      - RTC_DRV_DS1307     (stand-in for PCF85263, all variants)
      - TI_ADS1015         (stand-in for ADS1015, v3s/v3m)
      - INV_ICM42600       (stand-in for ICM42600 SPI, v3s/v3m)

    Reference: kernel/patches/saluki-kernel-changes.patch
    (the real ARM64 patch this config replaces)

    Verify with: lsmod | grep -E "ds1307|ads1015|icm426"
    (modules only load if matching hardware is present)
  '';
}
