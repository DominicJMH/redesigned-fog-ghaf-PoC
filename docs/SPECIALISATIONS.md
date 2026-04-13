# NixOS Build Deduplication Test Prototype

## Purpose

This folder contains a self-contained test prototype for the **Unified Kernel + Specialisations** strategies from `build-deduplication-analysis.md`.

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
│  unified-kernel.nix          All variant drivers as modules     │
│  default.nix                 Shared services, packages, config  │
│  verify-dedup.nix            Verification tooling               │
│                                                                 │
│  Kernel: built ONCE, shared by all specialisations              │
│  Closure: evaluated ONCE, inherited by all specialisations      │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  specialisation/salukiv3     hostname + NIC config + boot param │
│  specialisation/salukiv3s    hostname + NIC config + boot param │
│  specialisation/salukiv3m    hostname + dual-NIC config + param │
│                                                                 │
│  Each adds: ~5-10 unique store paths (etc, systemd units)       │
│  Each shares: ~99% of base closure (kernel, packages, services) │
└─────────────────────────────────────────────────────────────────┘
```

**Without both strategies:** 6 targets × (kernel build + full closure eval) = 6 expensive builds.
**With both strategies:** 1 kernel build + 1 closure eval + 6 thin deltas = ~1.1x the cost of a single build.

---

## What This Prototype Demonstrates

### Unified Kernel (`unified-kernel.nix`)
Applies a superset of all variant-specific kernel config options in the base system using `extraStructuredConfig` (no patch file needed):
- `RTC_DRV_DS1307=m` — stand-in for PCF85263 RTC (v3s/v3m/v3x)
- `TI_ADS1015=m` — stand-in for ADS1015 ADC (v3s/v3m)
- `INV_ICM42600=m` — stand-in for ICM42600 IMU (v3s/v3m)

All compiled as modules, so they only load at runtime if matching hardware is present.

### Base System (`default.nix`)
Simulates the shared fog-ghaf config that is identical across all hardware targets:
- Imports `unified-kernel.nix` (unified kernel) and `verify-dedup.nix` (verification tools)
- Common packages (vim, htop, tree, curl — standing in for the real fog-common packages)
- A mock "fog-service" systemd oneshot (standing in for the 13+ host services from orin.nix)
- Common networking config (bridge interface, firewall disabled)
- XFCE desktop + SSH for VM access
- A `/etc/base-info` marker file proving the base config is applied

### Verification Scripts (`verify-dedup.nix`)
Three scripts available inside the VM:
- **`show-variant`** — display current variant, kernel info, available specialisations
- **`verify-kernel-sharing`** — prove all specialisations use the exact same kernel derivation path
- **`verify-closure-sharing`** — measure store path overlap between base and each specialisation

### Specialisation Variants (`variants/*.nix`)

Each file is a NixOS module representing one hardware target's **userspace-only** delta. None of them touch the kernel — that's the whole point.

| File | Simulates | Key Differences |
|------|-----------|-----------------|
| `variants/salukiv3.nix` | Saluki v3 | Hostname, toshiba camera marker, single NIC link config |
| `variants/salukiv3s.nix` | Saluki v3s | Hostname, gmsl2 camera + ethernet-switch markers, single NIC link config |
| `variants/salukiv3m.nix` | Saluki v3m | Hostname, gmsl2 camera marker, dual NIC link config (wiredinternet + wiredinternet2) |

Each specialisation:
1. Sets a unique hostname (`salukiv3-test`, `salukiv3s-test`, `salukiv3m-test`)
2. Writes `/etc/variant-info` with the active variant name and hardware details
3. Adds variant-specific kernel **boot parameters** (identification only — does NOT trigger kernel rebuild)
4. Configures `systemd.network.links` (simulating NIC vendor:device differences per target)
5. Adds variant-specific packages (simulating camera/switch modules)

### Standalone Flake (`flake.nix`)
This folder is a **self-contained flake** — it does not depend on the root fog-ghaf flake or any of its inputs. It only needs nixpkgs. This keeps it portable and fast to evaluate.

Exposes:
- `nixosConfigurations.specialisation-test` — the full NixOS system config
- `packages.x86_64-linux.vm` (and `default`) — a QEMU VM script for immediate testing

## File Structure

```
test/specialisations/
├── docs/
│   ├── SPECIALISATIONS.md    # This file — overview + how-to
│   ├── UNIFIED-KERNEL.md     # Deep dive on unified kernel: patch analysis + implementation plan
│   └── VM-FACTORING.md       # VM factoring: analysis + implementation plan
├── flake.nix                 # Self-contained flake (nixpkgs only)
├── flake.lock                # Pinned nixpkgs
├── default.nix               # Base system config + specialisation definitions
├── unified-kernel.nix        # Unified kernel: superset kernel config for all variants
├── verify-dedup.nix          # Verification scripts (show-variant, verify-kernel-sharing, etc.)
└── variants/
    ├── salukiv3.nix          # Saluki v3 specialisation (userspace only, no kernel changes)
    ├── salukiv3s.nix         # Saluki v3s specialisation (userspace only, no kernel changes)
    └── salukiv3m.nix         # Saluki v3m specialisation (userspace only, no kernel changes)
```

## How to Build and Test

### Build the VM
```bash
cd test/specialisations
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
# 1. See current status (shows variant, kernel info, strategies active)
show-variant

# 2. Verify all specialisations share the same kernel (unified kernel)
verify-kernel-sharing
# → [OK] salukiv3  kernel == base kernel
# → [OK] salukiv3s kernel == base kernel
# → [OK] salukiv3m kernel == base kernel
# → RESULT: All specialisations share the same kernel derivation.

# 3. Measure closure overlap (specialisations)
verify-closure-sharing
# → >95% overlap between base and each specialisation

# 4. Switch to salukiv3s and verify
sudo /run/current-system/specialisation/salukiv3s/bin/switch-to-configuration switch
show-variant
# → Active variant: salukiv3s

# 5. Switch to salukiv3m (dual-NIC variant)
sudo /run/current-system/specialisation/salukiv3m/bin/switch-to-configuration switch
show-variant
# → Active variant: salukiv3m
```

### Verify from the Host (Outside the VM)

```bash
cd test/specialisations

# Base system closure size
nix path-info -rSh .#nixosConfigurations.specialisation-test.config.system.build.toplevel

# Kernel derivation path (should be the same for base and all specialisations)
nix eval .#nixosConfigurations.specialisation-test.config.system.build.kernel.drvPath
```

---

## How This Maps to Real fog-ghaf

| Prototype | Real fog-ghaf Equivalent |
|-----------|--------------------------|
| `unified-kernel.nix` | New `modules/unified-kernel/default.nix` applying combined v3s+v3m+v3x patch |
| `default.nix` base config | `orin.nix` + `fog-common` + `fog-host` + all shared modules |
| `variants/salukiv3.nix` | `modules/saluki/v3/salukiv3.nix` (minus `boot.kernelPatches`) + v3 hardware `extraModules` |
| `variants/salukiv3s.nix` | `modules/saluki/v3s/salukiv3s.nix` (minus `boot.kernelPatches`) + v3s hardware `extraModules` |
| `variants/salukiv3m.nix` | `modules/saluki/v3m/salukiv3m.nix` (minus `boot.kernelPatches`) + v3m hardware `extraModules` |
| Hostname change | `somvar` identifier propagated through the system |
| `boot.kernelParams` | Identification only — real kernel patches moved to unified module |
| `systemd.network.links` | NIC vendor:device ID matching for `wiredinternet` interface |
| `/etc/variant-info` | Device identity / sysconf propagation |

## Production Implementation Steps

### Step 1: Unified Kernel — Low risk, high impact

1. Create `modules/unified-kernel/fog-unified-kernel.patch` — take the v3s patch as the base (it's a superset of v3m), add the one extra hunk from v3x for `debian.nvidia-tegra/rules.d/arm64.mk`
2. Create `modules/unified-kernel/default.nix`:
   ```nix
   { pkgs, ... }: {
     boot.kernelPatches = [{
       name = "fog-unified-kernel-config";
       patch = {
         "36.4.3" = ./fog-unified-kernel.patch;
         "36.4.4" = ./fog-unified-kernel.patch;
       }."${pkgs.nvidia-jetpack.l4tMajorMinorPatchVersion}";
     }];
   }
   ```
3. Register in `modules/flake-module.nix` as `unified-kernel`
4. Add `self.nixosModules.unified-kernel` to the shared module list in `config-processor-hardware.nix`
5. Remove `boot.kernelPatches` from `modules/saluki/v3s/salukiv3s.nix`, `v3m/salukiv3m.nix`, `v3x/salukiv3x.nix`
6. Verify: `nix eval` the kernel `.drvPath` for all targets — should all be identical

### Step 2: Specialisations — Medium risk, needs flash format work

This is harder in production due to:
- **Different `somType` values** (`nx` vs `agx` vs `agx-industrial`) load different upstream Ghaf hardware modules, preventing a single base system. Would need 2-3 base systems at minimum.
- **Jetson flash format** expects one system per image. Specialisations produce bootloader entries for runtime switching. Would need a post-processing pipeline to extract per-specialisation toplevels for flashing.
- **`mkForce` priority conflicts** — fog-ghaf uses `lib.mkForce` ~20 times. Specialisation config merges via standard module priority — needs careful auditing.
- **Cross-compilation** uses `extendModules` already — need to verify specialisations survive this extension.

### Recommended order
1. **Unified Kernel** — do this first, standalone, low risk
2. **Conditional module imports** — pure cleanup, prevents derivation tainting
3. **Factor out admin-vm** — admin-vm is identical across all targets
4. **`extendModules` pipeline** — the architectural approach that subsumes specialisations without the flash format issue

## Caveats

- **First build compiles a kernel**: The `extraStructuredConfig` in `unified-kernel.nix` changes the kernel config, so it can't use the binary cache. Expect 10-30 minutes for the first build. Subsequent builds reuse the cached kernel.
- **x86_64 only**: This prototype runs on x86_64 with generic kernel drivers as stand-ins. Real fog-ghaf targets aarch64 with Jetson-specific drivers.
- **No VMs in this prototype**: Real fog-ghaf runs net-vm and admin-vm as microvms. This prototype doesn't include microvm testing — that's a separate concern (see VM factoring strategy).
- **`mkForce` interactions**: The real config uses `lib.mkForce` extensively. Specialisation config merges using the standard NixOS module system priority. Need to verify `mkForce` in specialisation config overrides base correctly.
