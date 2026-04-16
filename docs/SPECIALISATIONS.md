# Specialisations + Unified Kernel Strategy

## Purpose

This prototype demonstrates two complementary strategies working together:

**Unified Kernel** — one kernel build with all variant drivers compiled as modules, shared by every target.
**Specialisations** — one base NixOS evaluation with per-target specialisations that override only userspace config.

Together: one kernel + one base closure + thin per-target deltas = maximum build deduplication.

---

## How NixOS Specialisations Work

NixOS has a built-in `specialisation` option ([docs](https://nixos.org/manual/nixos/stable/#sec-specialisation)). When you define:

```nix
specialisation.salukiv3s.configuration = {
  networking.hostName = "salukiv3s";
  boot.kernelParams = [ "variant=salukiv3s" ];
};
```

NixOS builds the base system closure ONCE, then creates an additional profile at `/run/current-system/specialisation/salukiv3s/` that inherits the base but overrides the specified options. The bootloader gets entries for each specialisation.

At runtime you can switch between specialisations:
```bash
/run/current-system/specialisation/salukiv3s/bin/switch-to-configuration switch
```

## How the Unified Kernel Works

See **[UNIFIED-KERNEL.md](UNIFIED-KERNEL.md)** for the full analysis including:
- Detailed comparison of all 3 kernel patches (v3s, v3m, v3x)
- The exact unified superset patch
- Step-by-step production implementation plan
- Risk assessment

**TL;DR:** All variant kernel patches are additive config flags (`CONFIG_*=m`). v3s and v3m are byte-for-byte identical. v3x is a subset. One unified patch gives all targets the same kernel. Result: 6 kernel builds → 1, saving 150-300 minutes per CI run.

## How the Two Strategies Compose

```
┌─────────────────────────────────────────────────────────────────┐
│                    BASE SYSTEM (built ONCE)                     │
│                                                                 │
│  kernel/unified.nix        All variant drivers as modules       │
│  base.nix                  Shared services, packages, config    │
│  verify-dedup.nix          Verification tooling                 │
│                                                                 │
│  Kernel: built ONCE, shared by all specialisations              │
│  Closure: evaluated ONCE, inherited by all specialisations      │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  specialisation/salukiv3     hostname + camera + NIC config     │
│  specialisation/salukiv3s    hostname + camera + switch + NIC   │
│  specialisation/salukiv3m    hostname + camera + dual NIC       │
│                                                                 │
│  Each adds: ~5-10 unique store paths (etc, systemd units)       │
│  Each shares: ~99% of base closure (kernel, packages, services) │
└─────────────────────────────────────────────────────────────────┘
```

**Without both strategies:** 6 targets × (kernel build + full closure eval) = 6 expensive builds.
**With both strategies:** 1 kernel build + 1 closure eval + 6 thin deltas = ~1.1x the cost of a single build.

---

## What This Prototype Demonstrates

### Unified Kernel (`kernel/unified.nix`)
Applies a superset of all variant-specific kernel config options in the base system using `extraStructuredConfig`:
- `RTC_DRV_DS1307=m` — stand-in for PCF85263 RTC (v3s/v3m/v3x)
- `TI_ADS1015=m` — stand-in for ADS1015 ADC (v3s/v3m)
- `INV_ICM42600=m` — stand-in for ICM42600 IMU (v3s/v3m)

The real ARM64 patch from fog-ghaf is included at `kernel/patches/saluki-kernel-changes.patch` as a reference artifact — stored as ONE file, demonstrating the unified approach. In fog-ghaf this identical patch exists at two separate paths, causing two kernel builds.

### Base System (`base.nix`)
Simulates the shared fog-ghaf config that is identical across all hardware targets:
- Imports `kernel/unified.nix` (unified kernel) and `verify-dedup.nix` (verification tools)
- Common packages (vim, htop, tree, curl — standing in for the real fog-common packages)
- A mock "fog-service" systemd oneshot (standing in for the 13+ host services from orin.nix)
- Common networking config (bridge interface, firewall disabled)
- XFCE desktop + SSH for VM access

### Variant Directories (`variants/*/default.nix`)

Each variant is a self-contained directory. Open one `default.nix` and see everything about that variant — no jumping between 5 files:

| Directory | Simulates | Key Features |
|-----------|-----------|--------------|
| `variants/salukiv3/` | Saluki v3 | Toshiba camera import, single NIC, gpio-keys DTS |
| `variants/salukiv3s/` | Saluki v3s | GMSL2 camera + ethernet-switch imports, single NIC, 301-line DTS |
| `variants/salukiv3m/` | Saluki v3m | GMSL2 camera import, dual NIC, overlay DTS + PCI passthrough DTS |

Each variant:
1. Imports the peripheral modules it needs (camera, switch) from `peripherals/`
2. Sets a unique hostname
3. Has co-located `.dts` files documenting the real hardware topology
4. Shows the production kernel patch and DT overlay code as comments
5. Configures `systemd.network.links` for NIC naming

### Peripheral Modules (`peripherals/`)

Plain NixOS config fragments — no `mkEnableOption`/`mkIf` boilerplate. Variants import them directly:

```nix
# In variants/salukiv3s/default.nix:
imports = [
  ../../peripherals/camera-gmsl2.nix
  ../../peripherals/ethernet-switch.nix
];
```

The specialisation mechanism handles "which variant gets which config." No dispatcher module needed.

### Co-located Device Trees

Each variant directory contains its real `.dts` files from fog-ghaf:
- `salukiv3/salukiv3-gpio-keys.dts` — 32 lines (power button)
- `salukiv3s/salukiv3s-overlay.dts` — 301 lines (tachometer, ADS1015 ADC, ICM42602 IMU, USB, GPIO)
- `salukiv3m/salukiv3m-overlay.dts` — 300 lines (similar to v3s)
- `salukiv3m/salukiv3m-pci-passthrough.dts` — 26 lines (IOMMU isolation for dual NIC)

These are reference artifacts on x86_64. On real Jetson hardware they would be applied via `hardware.deviceTree.overlays`.

### Verification Scripts (`verify-dedup.nix`)
Three scripts available inside the VM:
- **`show-variant`** — display current variant, kernel info, available specialisations
- **`verify-kernel-sharing`** — prove all specialisations use the exact same kernel derivation path
- **`verify-closure-sharing`** — measure store path overlap between base and each specialisation

---

## File Structure

```
.
├── flake.nix                    # Self-contained flake (nixpkgs only)
├── base.nix                     # Base system + specialisation definitions
├── verify-dedup.nix             # Verification scripts
├── kernel/
│   ├── unified.nix              # Unified kernel config
│   └── patches/
│       └── saluki-kernel-changes.patch  # Real ARM64 patch (ONE copy)
├── variants/
│   ├── salukiv3/
│   │   ├── default.nix          # Variant config (imports camera-toshiba)
│   │   └── salukiv3-gpio-keys.dts
│   ├── salukiv3s/
│   │   ├── default.nix          # Variant config (imports camera-gmsl2 + switch)
│   │   └── salukiv3s-overlay.dts
│   └── salukiv3m/
│       ├── default.nix          # Variant config (imports camera-gmsl2, dual NIC)
│       ├── salukiv3m-overlay.dts
│       └── salukiv3m-pci-passthrough.dts
├── peripherals/
│   ├── camera-toshiba.nix
│   ├── camera-gmsl2.nix
│   └── ethernet-switch.nix
└── vms/                         # See VM-FACTORING.md
```

## How to Build and Test

### Build the VM
```bash
nix build .#vm
```

Note: first build compiles a kernel from source (~10-30 min) because `extraStructuredConfig` changes the kernel config away from the binary cache. Subsequent builds are instant.

### Run the VM
```bash
./result/bin/run-specialisation-base-vm
```

XFCE desktop auto-logs in as `test` user (password: `test`, passwordless sudo). Open a terminal for the commands below.

### Inside the VM

```bash
# 1. See current status
show-variant

# 2. Verify all specialisations share the same kernel (unified kernel)
verify-kernel-sharing
# → [OK] salukiv3  kernel == base kernel
# → [OK] salukiv3s kernel == base kernel
# → [OK] salukiv3m kernel == base kernel

# 3. Measure closure overlap (specialisations)
verify-closure-sharing
# → >95% overlap between base and each specialisation

# 4. Switch to salukiv3s
sudo /run/current-system/specialisation/salukiv3s/bin/switch-to-configuration switch
show-variant
# → Active variant: salukiv3s
# → Camera: gmsl2-alvium
# → Ethernet-switch: microchip KSZ9477
```

### Verify from the Host

```bash
# Kernel derivation path (should be the same for base and all specialisations)
nix eval .#nixosConfigurations.specialisation-test.config.system.build.kernel.drvPath
```

---

## How This Maps to Real fog-ghaf

| Prototype | Real fog-ghaf Equivalent |
|-----------|--------------------------|
| `kernel/unified.nix` | New unified kernel module applying combined v3s+v3m+v3x patch |
| `kernel/patches/saluki-kernel-changes.patch` | `modules/saluki/v3s/patches/salukiv3s-kernel-changes.patch` (but ONE copy, not two) |
| `base.nix` base config | `orin.nix` + `fog-common` + `fog-host` + all shared modules |
| `variants/salukiv3s/default.nix` | `modules/saluki/v3s/salukiv3s.nix` + `hardware/nvidia-jetson-orin-nx-salukiv3s.nix` (combined) |
| `variants/salukiv3s/salukiv3s-overlay.dts` | `modules/saluki/v3s/dt/tegra234-p3767-p3768-salukiv3s.dts` (same file, co-located) |
| `peripherals/camera-gmsl2.nix` | `modules/camera/camera-gmsl2-alvium.nix` (without mkEnableOption) |
| `peripherals/ethernet-switch.nix` | `modules/ethernet-switch/switch-microchip.nix` (without mkEnableOption) |
| Specialisation imports | `config-processor-hardware.nix` dispatcher (eliminated) |

### Structural improvements over fog-ghaf

| Concern | fog-ghaf (current) | This PoC |
|---------|-------------------|----------|
| Files to read per variant | 5+ across 4 directories | 1 file in 1 directory |
| Kernel patches for v3s+v3m | 2 identical files at different paths | 1 file at `kernel/patches/` |
| Peripheral module boilerplate | `mkEnableOption` + `mkIf` per module | Plain import |
| Variant → module dispatch | `config-processor-hardware.nix` if/else | Specialisation imports directly |
| Device tree location | Separate from variant config | Co-located in variant directory |

## Production Implementation Steps

### Step 1: Unified Kernel — Low risk, high impact

1. Create `modules/unified-kernel/fog-unified-kernel.patch` — take the v3s patch as base, add the extra v3x hunk
2. Create `modules/unified-kernel/default.nix` with `boot.kernelPatches`
3. Register in `modules/flake-module.nix`, add to shared module list
4. Remove `boot.kernelPatches` from `salukiv3s.nix`, `salukiv3m.nix`, `salukiv3x.nix`
5. Verify: `nix eval` the kernel `.drvPath` for all targets — should all be identical

### Step 2: Restructure variant modules (optional, bigger change)

The structural improvements demonstrated here (co-located DTS, no dispatcher, simplified peripherals) could be adopted incrementally:

1. Move device tree files into the variant directory alongside the module `.nix` file
2. Replace `mkEnableOption`/`mkIf` on peripheral modules with direct imports where possible
3. Evaluate whether `config-processor-hardware.nix` can be simplified or removed

### Recommended order
1. **Unified Kernel** — do this first, standalone, low risk
2. **Conditional module imports** — pure cleanup, prevents derivation tainting
3. **Factor out admin-vm** — admin-vm is identical across all targets
4. **`extendModules` pipeline** — the architectural approach that subsumes specialisations without the flash format issue

## Caveats

- **First build compiles a kernel**: The `extraStructuredConfig` changes the kernel config, so it can't use the binary cache. Expect 10-30 minutes for the first build. Subsequent builds reuse the cached kernel.
- **x86_64 only**: This prototype runs on x86_64 with generic kernel drivers as stand-ins. The NixOS module system, specialisations, and `boot.kernelPatches` work identically on aarch64 — the PoC could be extended to target both architectures.
- **Device trees are reference artifacts**: The `.dts` files are real fog-ghaf artifacts but cannot be applied on x86_64 (`hardware.deviceTree.overlays` is ARM-specific). They document the hardware topology each variant needs.
- **Peripheral modules are stubs**: The camera and ethernet-switch modules install stand-in packages and write marker files. In production they would patch nvidia-oot-modules and apply device tree overlays.
- **`mkForce` interactions**: The real config uses `lib.mkForce` extensively. Specialisation config merges using the standard NixOS module system priority. Need to verify `mkForce` in specialisation config overrides base correctly.
