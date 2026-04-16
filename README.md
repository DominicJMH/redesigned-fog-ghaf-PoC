# fog-ghaf Build Deduplication Prototype

fog-ghaf currently builds each hardware target as an independent `lib.nixosSystem` evaluation. Six targets, two variants each (debug/release), two architectures — that's up to 24 system evaluations, most of which produce nearly identical closures. The kernel alone takes 30-60 minutes to compile, and right now it gets compiled multiple times with the same output.

This prototype demonstrates three strategies to eliminate that redundancy, running on x86_64 in a QEMU VM so you can test without Jetson hardware.

## The problems

### Duplicated kernel builds

Three of the six targets apply kernel patches via `boot.kernelPatches`. The v3s and v3m patches are byte-for-byte identical but stored at different filesystem paths — Nix sees different inputs and builds two identical kernels. The v3x patch is a strict subset of the other two. The remaining three targets (v3, agx, agx64) have no kernel patches at all.

Result: up to 6 kernel compilations per CI run, where 1 would suffice.

### Duplicated system closures

All six targets share the same `orin.nix` profile, the same `fog-common` and `fog-host` modules, the same packages, the same services. The per-target differences are tiny: a hostname, a NIC match rule, maybe a camera driver package. Yet each target evaluates the entire NixOS module tree from scratch.

Result: 6 full closure evaluations with >95% overlap in their store paths.

### Duplicated VM builds

Each target defines an admin-vm and a net-vm inline in its hardware config. The admin-vm `extraModules` are identical across all six targets — same writable store overlay, same NAT config, same ethint0 setup. The net-vm is ~80% shared, differing only in which NIC vendor:device ID to match.

Result: 12 VM builds (6 admin-vm + 6 net-vm), most of them redundant.

## The strategies

### Unified kernel

Combine all variant kernel patches into a single superset. Every driver that any target needs gets compiled as a kernel module (`=m`). Modules only load at runtime if matching hardware is present, so unused drivers have zero cost.

In this prototype, `kernel/unified.nix` applies the superset config via `extraStructuredConfig` (the x86_64-functional mechanism). The real ARM64 patch is included as a reference artifact at `kernel/patches/saluki-kernel-changes.patch` — stored as ONE file, not duplicated per-variant as in current fog-ghaf.

**What it saves:** 6 kernel builds become 1. That's 150-300 minutes of CI time per full run.

**Tradeoffs:** The kernel image grows by ~100-200KB (0.5%) from three small driver modules. Drivers for hardware that isn't present on a given board will exist in the modules directory but never load.

### Specialisations

NixOS has a built-in [`specialisation`](https://nixos.org/manual/nixos/stable/#sec-specialisation) mechanism. You define one base system, then declare per-target specialisations that override specific options. NixOS evaluates the base closure once and creates thin profiles for each specialisation that inherit everything and only change what they need.

In this prototype, `base.nix` defines the base system and three specialisations (salukiv3, salukiv3s, salukiv3m). Each specialisation imports its variant directory, which sets a hostname, imports peripheral modules, and configures NIC links. You can switch between them at runtime.

**What it saves:** 6 full closure evaluations become 1 base + 6 thin deltas. Each specialisation adds ~5-10 unique store paths on top of the shared base.

**Tradeoffs:** Harder to adopt in production — different SoM types load different upstream Ghaf modules, Jetson flash format expects one system per image, `mkForce` conflicts need auditing. See `docs/SPECIALISATIONS.md`.

### VM factoring

Extract the shared admin-vm and net-vm definitions into common modules instead of duplicating them inline across every hardware config.

In this prototype, `vms/common-admin-vm.nix` contains the shared admin-vm config and `vms/common-net-vm.nix` contains the shared net-vm base. Per-target NIC overlays live in `vms/net-vm-variants/`. The flake exposes these as separate `nixosConfigurations` so you can verify derivation sharing with `nix eval`.

**What it saves:** 6 admin-vm builds become 1 (configs are identical). 6 net-vm builds collapse to ~4 unique ones (v3 and v3s share the same Realtek NIC, producing identical derivations).

## Quick start

```bash
# Build the VM (first build compiles a kernel — ~10-30 min)
nix build .#vm

# Run it (XFCE desktop, auto-login as 'test' user, password: 'test')
./result/bin/run-specialisation-base-vm
```

Inside the VM:

```bash
show-variant              # see current system info
verify-kernel-sharing     # prove all specialisations share one kernel
verify-closure-sharing    # measure closure overlap percentages
verify-vm-sharing         # instructions for host-side VM verification
```

Switch between specialisations:

```bash
sudo /run/current-system/specialisation/salukiv3s/bin/switch-to-configuration switch
show-variant   # now shows salukiv3s
```

Verify VM factoring from the host:

```bash
# admin-vm: one derivation for all targets
nix eval .#nixosConfigurations.admin-vm.config.system.build.toplevel.drvPath

# net-vm: v3 and v3s produce the same derivation (same NIC)
nix eval .#nixosConfigurations.net-vm-salukiv3.config.system.build.toplevel.drvPath
nix eval .#nixosConfigurations.net-vm-salukiv3s.config.system.build.toplevel.drvPath

# net-vm: v3m is different (dual NIC) but shares >95% of the closure
nix eval .#nixosConfigurations.net-vm-salukiv3m.config.system.build.toplevel.drvPath
```

## File structure

```
.
├── flake.nix                    # Self-contained flake (only needs nixpkgs)
├── base.nix                     # Base system + specialisation definitions
├── verify-dedup.nix             # Verification scripts for the VM
│
├── kernel/
│   ├── unified.nix              # Unified kernel config (extraStructuredConfig)
│   └── patches/
│       └── saluki-kernel-changes.patch  # Real ARM64 patch from fog-ghaf (ONE copy)
│
├── variants/                    # Each variant is a directory with co-located DTS
│   ├── salukiv3/
│   │   ├── default.nix          # Variant config: imports camera, sets NIC, etc.
│   │   └── salukiv3-gpio-keys.dts       # Real device tree overlay from fog-ghaf
│   ├── salukiv3s/
│   │   ├── default.nix          # Imports camera + ethernet-switch peripherals
│   │   └── salukiv3s-overlay.dts        # Real DTS (301 lines: ADC, IMU, USB, GPIO)
│   └── salukiv3m/
│       ├── default.nix          # Dual NIC config, GMSL2 camera
│       ├── salukiv3m-overlay.dts        # Real DTS (300 lines)
│       └── salukiv3m-pci-passthrough.dts  # PCI IOMMU isolation for dual NIC
│
├── peripherals/                 # Shared hardware modules (plain config, no boilerplate)
│   ├── camera-toshiba.nix       # Toshiba+Alvium camera (used by v3)
│   ├── camera-gmsl2.nix        # GMSL2 Alvium camera (used by v3s, v3m)
│   └── ethernet-switch.nix     # Microchip KSZ9477 switch (used by v3s)
│
├── vms/                         # VM factoring
│   ├── common-admin-vm.nix      # Shared admin-vm config (built once)
│   ├── common-net-vm.nix        # Shared net-vm base config
│   └── net-vm-variants/
│       ├── salukiv3.nix         # v3 NIC match rule
│       ├── salukiv3s.nix        # v3s NIC match rule (same as v3)
│       └── salukiv3m.nix        # v3m dual-NIC match rules
│
└── docs/
    ├── SPECIALISATIONS.md       # Deep dive on specialisations + unified kernel
    ├── UNIFIED-KERNEL.md        # Kernel patch analysis + unified patch
    └── VM-FACTORING.md          # VM config analysis + factoring approach
```

### Design principles (improvements over fog-ghaf)

**Variant-centric layout.** In fog-ghaf, understanding one variant requires reading 5+ files across `hardware/`, `modules/saluki/`, `modules/camera/`, `modules/ethernet-switch/`, and `config-processor-hardware.nix`. Here, each variant is a self-contained directory — open `variants/salukiv3s/default.nix` and see everything: which camera, which switch, which DT overlay, which NIC config, which kernel features it needs.

**One patch, not two.** fog-ghaf stores identical kernel patches at `v3s/patches/` and `v3m/patches/`. This PoC stores it once at `kernel/patches/`. The absence of duplication IS the demonstration.

**No mkEnableOption/mkIf boilerplate.** Peripheral modules are plain NixOS config fragments that variants import directly. The specialisation mechanism handles "which variant gets which config" — no need for a second dispatch layer with boolean flags.

**No dispatcher.** fog-ghaf's `config-processor-hardware.nix` conditionally enables modules based on variant name. With specialisations, each variant imports exactly what it needs. The dispatcher is eliminated.

**Co-located device trees.** Each variant's `.dts` files live alongside its `default.nix`. When reading a variant config, you can inspect its device tree in the same directory — no jumping to a separate `modules/saluki/v3s/dt/` path.

## What's real vs. what's a stub

### Actually functional on x86_64
- **`extraStructuredConfig`** in `kernel/unified.nix` genuinely modifies the kernel `.config`. The built kernel has `CONFIG_RTC_DRV_DS1307=m`, `CONFIG_TI_ADS1015=m`, etc. Verify with `zcat /proc/config.gz | grep ADS1015` inside the VM.
- **Specialisations** genuinely share one kernel derivation and produce >95% closure overlap.
- **VM factoring** — `net-vm-salukiv3` and `net-vm-salukiv3s` genuinely produce the same derivation hash.

### Reference artifacts (not applied on x86_64)
- **Device tree overlays** (`.dts` files) — real files from fog-ghaf, but `hardware.deviceTree.overlays` doesn't exist on x86_64. They document what hardware each variant has.
- **Kernel patch** (`kernel/patches/saluki-kernel-changes.patch`) — real ARM64 patch from fog-ghaf. On x86_64, `extraStructuredConfig` is used instead.
- **Peripheral modules** — install `usbutils`/`ethtool` as stand-ins and write marker files. In production they'd patch nvidia-oot-modules and apply camera/switch DT overlays.

## Architecture limitations

This prototype runs on **x86_64 only**. The flake hardcodes `system = "x86_64-linux"`. There's no fundamental barrier to also targeting `aarch64-linux` — the NixOS module system, specialisations, and `boot.kernelPatches` work identically across architectures. On aarch64 with Jetson hardware, the kernel patch and device tree overlays could be applied directly instead of using x86_64 stand-ins.

It also doesn't test:
- **MicroVM nesting** — VM factoring is verified by comparing derivation paths, not by running actual microvms inside the QEMU VM.
- **Flash pipeline** — Jetson images need a specific format. Specialisations produce bootloader entries, not separate flashable images.
- **Cross-compilation** — this builds natively on x86_64. Real fog-ghaf cross-compiles from x86_64 to aarch64.

## Recommended adoption order

1. **Unified kernel** — standalone change, low risk, highest impact. Just merge the kernel patches and verify derivation paths match.
2. **VM factoring** — code organization improvement. Extract shared admin-vm/net-vm modules, replace inline definitions.
3. **Conditional module imports** — stop targets from pulling in modules they don't use (camera drivers, ethernet-switch config).
4. **Specialisations or `extendModules` pipeline** — the big architectural change. Evaluate whether specialisations or `extendModules` is more practical given the flash format constraints.
