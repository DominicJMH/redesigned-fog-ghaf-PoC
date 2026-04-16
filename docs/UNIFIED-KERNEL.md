# Unified Kernel Strategy

## Problem

Each Saluki variant applies different `boot.kernelPatches`, forcing a **separate kernel compilation per target**. The Jetson kernel takes 30-60+ minutes to compile. With 6 targets, that's up to 6 kernel builds.

## Analysis of Existing Patches

### What each target patches

| Target | Patch File | Changes |
|--------|-----------|---------|
| **v3** | None | No kernel patches (only device tree overlay) |
| **v3s** | `modules/saluki/v3s/patches/salukiv3s-kernel-changes.patch` | `defconfig` + `debian.nvidia-tegra-igx/rules.d/arm64.mk` |
| **v3m** | `modules/saluki/v3m/patches/salukiv3m-kernel-changes.patch` | Identical to v3s (byte-for-byte same content) |
| **v3x** | `modules/saluki/v3x/patches/salukiv3x-kernel-changes.patch` | Subset of v3s + extra `debian.nvidia-tegra/rules.d/arm64.mk` hunk |
| **agx** | None | No kernel patches |
| **agx64** | None | No kernel patches |

### Detailed patch contents

**v3s patch** (and v3m — they're identical):
```diff
# arch/arm64/configs/defconfig
+CONFIG_RTC_DRV_PCF85263=m      # PCF85263 real-time clock driver (I2C)
+CONFIG_TI_ADS1015=y            # TI ADS1015 analog-to-digital converter
+CONFIG_INV_ICM42600_SPI=m      # InvenSense ICM-42600 IMU over SPI

# debian.nvidia-tegra-igx/rules.d/arm64.mk
+do_odm_drivers = true          # Enable building out-of-tree (ODM) drivers
```

**v3x patch** (subset of v3s, plus one extra file):
```diff
# arch/arm64/configs/defconfig
+CONFIG_RTC_DRV_PCF85263=m      # Same RTC driver as v3s/v3m

# debian.nvidia-tegra-igx/rules.d/arm64.mk
+do_odm_drivers = true          # Same as v3s/v3m

# debian.nvidia-tegra/rules.d/arm64.mk  ← EXTRA (v3x targets AGX Industrial)
+do_odm_drivers = true
```

### Key findings

1. **v3s and v3m are the exact same patch** stored at different filesystem paths. Nix treats them as different derivation inputs because the path differs, even though the content is identical. This forces two kernel builds for the same output.

2. **v3x is a strict subset of v3s/v3m** — it only adds the RTC driver and ODM flag. The v3s/v3m patches add those plus ADS1015 and ICM42600.

3. **All patches touch `defconfig` and `arm64.mk`** at the same locations with additive changes. They don't conflict.

4. **v3, agx, and agx64 have no kernel patches at all.**

## Solution: Unified Superset Patch

Create one patch that is the union of all three. This prototype stores it at **`kernel/patches/saluki-kernel-changes.patch`** — a single file instead of the two duplicates in fog-ghaf:

```diff
diff --git a/arch/arm64/configs/defconfig b/arch/arm64/configs/defconfig
--- a/arch/arm64/configs/defconfig
+++ b/arch/arm64/configs/defconfig
@@ -980,6 +980,7 @@ CONFIG_RTC_DRV_DS1307=m
 CONFIG_RTC_DRV_HYM8563=m
 CONFIG_RTC_DRV_MAX77686=y
 CONFIG_RTC_DRV_RK808=m
+CONFIG_RTC_DRV_PCF85263=m
 CONFIG_RTC_DRV_PCF85363=m
 CONFIG_RTC_DRV_M41T80=m
 CONFIG_RTC_DRV_RX8581=m
@@ -1163,9 +1164,11 @@ CONFIG_MAX9611=m
 CONFIG_QCOM_SPMI_VADC=m
 CONFIG_QCOM_SPMI_ADC5=m
 CONFIG_ROCKCHIP_SARADC=m
+CONFIG_TI_ADS1015=y
 CONFIG_IIO_CROS_EC_SENSORS_CORE=m
 CONFIG_IIO_CROS_EC_SENSORS=m
 CONFIG_BMG160=m
+CONFIG_INV_ICM42600_SPI=m
 CONFIG_IIO_ST_LSM6DSX=m
 CONFIG_IIO_CROS_EC_LIGHT_PROX=m
 CONFIG_SENSORS_ISL29018=m
diff --git a/debian.nvidia-tegra-igx/rules.d/arm64.mk b/debian.nvidia-tegra-igx/rules.d/arm64.mk
--- a/debian.nvidia-tegra-igx/rules.d/arm64.mk
+++ b/debian.nvidia-tegra-igx/rules.d/arm64.mk
@@ -21,3 +21,5 @@ do_tools_bpftool = true
 do_dtbs		= true
 do_zfs		= false
 do_libc_dev_package	= false
+
+do_odm_drivers = true
diff --git a/debian.nvidia-tegra/rules.d/arm64.mk b/debian.nvidia-tegra/rules.d/arm64.mk
--- a/debian.nvidia-tegra/rules.d/arm64.mk
+++ b/debian.nvidia-tegra/rules.d/arm64.mk
@@ -21,3 +21,5 @@ do_tools_bpftool = true
 do_dtbs		= true
 do_zfs		= false
 do_libc_dev_package	= false
+
+do_odm_drivers = true
```

## How This Prototype Implements It

### Functional mechanism (x86_64)

Since the real ARM64 patch can't apply to an x86_64 kernel, `kernel/unified.nix` uses `extraStructuredConfig` with x86_64-equivalent drivers:

```nix
boot.kernelPatches = [{
  name = "fog-unified-drivers";
  patch = null;
  extraStructuredConfig = with lib.kernel; {
    RTC_DRV_DS1307 = module;     # stand-in for PCF85263
    TI_ADS1015 = module;         # same driver, exists on x86_64
    INV_ICM42600 = module;       # same driver, exists on x86_64
    INV_ICM42600_I2C = module;
  };
}];
```

This is **actually functional** — the built kernel genuinely has these config options set. Verify inside the VM:
```bash
zcat /proc/config.gz | grep -E 'ADS1015|ICM42600|DS1307'
```

### Reference artifact (ARM64)

The real patch is at `kernel/patches/saluki-kernel-changes.patch` — a verbatim copy from fog-ghaf. It demonstrates:
- The exact format of the production patch
- That v3s and v3m patches are identical (this is ONE file, not two)
- What the unified superset patch would look like

### Where each variant documents its kernel needs

Each variant's `default.nix` has a header comment listing which kernel features it requires and pointing to the unified kernel config:

```
# Kernel: Needs PCF85263 RTC + ADS1015 ADC + ICM42600 IMU → in unified kernel
#         See kernel/patches/saluki-kernel-changes.patch (shared with v3m)
```

The commented-out production `boot.kernelPatches` code in each variant shows exactly what fog-ghaf currently does and what the unified approach replaces.

## Production Implementation Plan

### Step 1: Create the unified patch

```
modules/unified-kernel/fog-unified-kernel.patch
```

Take the v3x patch as the starting point (it already has the `debian.nvidia-tegra/rules.d/arm64.mk` hunk that v3s/v3m don't), then add the two missing config lines from v3s (`CONFIG_TI_ADS1015=y` and `CONFIG_INV_ICM42600_SPI=m`). The result is the unified diff shown above.

### Step 2: Create the module

```nix
# modules/unified-kernel/default.nix
{ pkgs, ... }: {
  boot.kernelPatches = [
    {
      name = "fog-unified-kernel-config";
      patch =
        {
          "36.4.3" = ./fog-unified-kernel.patch;
          "36.4.4" = ./fog-unified-kernel.patch;
        }
        ."${pkgs.nvidia-jetpack.l4tMajorMinorPatchVersion}";
    }
  ];
}
```

### Step 3: Register in flake-module.nix

```nix
# In modules/flake-module.nix, add:
unified-kernel.imports = [
  ./unified-kernel/default.nix
];
```

### Step 4: Add to config-processor-hardware.nix

Add `self.nixosModules.unified-kernel` to the shared module list (alongside `fog-common`, `fog-host`, etc.).

### Step 5: Remove per-variant kernel patches

Remove `boot.kernelPatches` from:
- `modules/saluki/v3s/salukiv3s.nix` (lines 19-28)
- `modules/saluki/v3m/salukiv3m.nix` (lines 54-62)
- `modules/saluki/v3x/salukiv3x.nix` (the kernel patch section)

These modules keep their device tree overlays, PCI passthrough config, and everything else — only the `boot.kernelPatches` block is removed.

### Step 6: Verify

```bash
# Compare kernel derivation paths across all targets (should be identical)
nix eval .#nixosConfigurations.nvidia-jetson-orin-nx-salukiv3-debug.config.system.build.kernel.drvPath
nix eval .#nixosConfigurations.nvidia-jetson-orin-nx-salukiv3s-debug.config.system.build.kernel.drvPath
nix eval .#nixosConfigurations.nvidia-jetson-orin-nx-salukiv3m-debug.config.system.build.kernel.drvPath

# All three should output the SAME .drv path
```

## Risk Assessment

### What could go wrong

| Risk | Likelihood | Impact | Mitigation |
|------|-----------|--------|------------|
| Patches don't apply cleanly to L4T kernel | Low | Build fails immediately (obvious) | Test with `nix build` — if the patch doesn't apply, it errors out right away |
| Extra drivers cause kernel size increase | Very Low | Negligible (~100KB for 3 modules) | Modules are tiny; `=m` means they're separate `.ko` files not compiled into vmlinux |
| `do_odm_drivers` causes issues on non-ODM targets | Very Low | None expected | ODM build flag only affects the build process — if no ODM drivers match, nothing happens |
| ADS1015 compiled as `=y` affects non-v3s targets | Very Low | None | I2C driver only probes if the device tree declares the device. No device tree entry = no probe |

### Why this is safe

1. **`CONFIG_*=m` (module)**: compiled as a loadable kernel module (`.ko` file). Only loaded at runtime if `modprobe` is called or udev matches hardware. No matching hardware = module never loads.

2. **`CONFIG_TI_ADS1015=y` (built-in)**: compiled into the kernel image, but the I2C subsystem only instantiates the driver if a matching device tree node exists. No DT entry for ADS1015 on v3/agx = driver initializes but finds no devices.

3. **`do_odm_drivers = true`**: a debian build system flag that enables compiling out-of-tree drivers during kernel build. If no ODM driver source trees are present (as on non-saluki targets), nothing extra is built.

4. **Kernel image size increase**: ~100-200KB total for 3 small drivers. The Jetson kernel image is ~30MB. This is a 0.5% increase.

## What This Achieves

```
BEFORE: 6 targets × 1 kernel build each = up to 6 kernel compilations
        (v3s and v3m compile identical kernels from different paths)

AFTER:  1 unified kernel compilation shared by all 6 targets
        Saves: 150-300 minutes of kernel build time per full CI run
```

This is the single highest-impact, lowest-risk optimization from the deduplication analysis.
