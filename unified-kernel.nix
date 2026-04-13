# Unified Kernel Module
#
# Demonstrates applying a superset of all hardware-variant kernel configs
# in the BASE system, so every specialisation shares the same kernel derivation.
#
# In real fog-ghaf this would be the combined PCF85263 + ADS1015 + ICM42600
# config options from v3s/v3m/v3x patches. Here we use x86_64-safe equivalents
# to demonstrate the concept.
#
# The key principle: enable ALL variant-specific drivers as modules (=m) in one
# kernel. Modules only load at runtime if matching hardware is present, so
# unused drivers have zero runtime cost.
#
{ lib, pkgs, ... }: {

  # ── Unified kernel config (superset of all variants) ──────────────────
  #
  # Real fog-ghaf equivalents:
  #   CONFIG_RTC_DRV_PCF85263=m     → needed by v3s, v3m, v3x
  #   CONFIG_TI_ADS1015=y           → needed by v3s, v3m
  #   CONFIG_INV_ICM42600_SPI=m     → needed by v3s, v3m
  #   do_odm_drivers = true         → needed by v3s, v3m, v3x
  #
  # x86_64 test equivalents (safe, loadable kernel modules):
  boot.kernelPatches = [
    {
      name = "fog-unified-drivers";
      patch = null;
      extraStructuredConfig = with lib.kernel; {
        # Stand-in for PCF85263 RTC driver (all saluki variants)
        RTC_DRV_DS1307 = module;       # I2C RTC driver (already in most kernels)

        # Stand-in for TI ADS1015 ADC (v3s, v3m)
        TI_ADS1015 = module;

        # Stand-in for ICM42600 IMU (v3s, v3m)
        INV_ICM42600 = module;
        INV_ICM42600_I2C = module;
      };
    }
  ];

  # Marker proving unified kernel is active
  environment.etc."kernel-info".text = ''
    Kernel strategy: UNIFIED
    All variant drivers compiled into one kernel as modules.
    Variants share this kernel — no per-target kernel rebuilds.

    Included drivers (as modules):
      - RTC_DRV_DS1307     (stand-in for PCF85263, all variants)
      - TI_ADS1015         (stand-in for ADS1015, v3s/v3m)
      - INV_ICM42600       (stand-in for ICM42600 SPI, v3s/v3m)

    Verify with: lsmod | grep -E "ds1307|ads1015|icm426"
    (modules only load if matching hardware is present)
  '';
}
