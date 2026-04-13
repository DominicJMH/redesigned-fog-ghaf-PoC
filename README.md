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

In this prototype, `unified-kernel.nix` applies the superset config via `extraStructuredConfig`. In production, it would be a single unified patch file applied to all targets.

**What it saves:** 6 kernel builds become 1. That's 150-300 minutes of CI time per full run.

**Tradeoffs:** The kernel image grows by ~100-200KB (0.5%) from three small driver modules. Drivers for hardware that isn't present on a given board will exist in the modules directory but never load. If a future target needs a kernel config that conflicts with existing ones (not just additive `=m` flags), this approach would need revisiting — but all current patches are purely additive.

### Specialisations

NixOS has a built-in [`specialisation`](https://nixos.org/manual/nixos/stable/#sec-specialisation) mechanism. You define one base system, then declare per-target specialisations that override specific options. NixOS evaluates the base closure once and creates thin profiles for each specialisation that inherit everything and only change what they need.

In this prototype, `default.nix` defines the base system and three specialisations (salukiv3, salukiv3s, salukiv3m). Each specialisation sets a hostname, NIC link rules, and variant-specific packages. You can switch between them at runtime.

**What it saves:** 6 full closure evaluations become 1 base + 6 thin deltas. Each specialisation adds ~5-10 unique store paths on top of the shared base.

**Tradeoffs:** This is harder to adopt in production than the unified kernel. The main obstacles:
- **Different SoM types** (`nx` vs `agx` vs `agx-industrial`) load different upstream Ghaf hardware modules, so you'd need 2-3 base systems rather than one.
- **Jetson flash format** expects one system per image. Specialisations produce bootloader entries for runtime switching, not separate flashable images. You'd need a pipeline to extract per-specialisation toplevels.
- **`mkForce` conflicts** — fog-ghaf uses `lib.mkForce` about 20 times. Specialisation config merges via standard module priority, which needs careful auditing against existing force overrides.
- **Cross-compilation** already uses `extendModules` — specialisations need to survive that extension.

### VM factoring

Extract the shared admin-vm and net-vm definitions into common modules instead of duplicating them inline across every hardware config.

In this prototype, `vms/common-admin-vm.nix` contains the shared admin-vm config and `vms/common-net-vm.nix` contains the shared net-vm base. Per-target NIC overlays live in `vms/net-vm-variants/`. The flake exposes these as separate `nixosConfigurations` so you can verify derivation sharing with `nix eval`.

**What it saves:** 6 admin-vm builds become 1 (configs are identical). 6 net-vm builds collapse to ~4 unique ones (v3 and v3s share the same Realtek NIC, producing identical derivations).

**Tradeoffs:** Very few. This is mostly a code organization improvement. The risk is low because admin-vm modules are leaf configs with no priority conflicts, and the per-target net-vm deltas are small and well-isolated. The main thing to watch for is that `import`ing from a shared path (rather than defining inline) changes the Nix store path identity — but that's exactly the point.

## Quick start

```bash
cd test/specialisations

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
test/specialisations/
├── README.md                    # This file
├── flake.nix                    # Self-contained flake (only needs nixpkgs)
├── flake.lock                   # Pinned nixpkgs
├── default.nix                  # Base system + specialisation definitions
├── unified-kernel.nix           # Superset kernel config for all variants
├── verify-dedup.nix             # Verification scripts for the VM
├── variants/
│   ├── salukiv3.nix             # v3 specialisation (userspace only)
│   ├── salukiv3s.nix            # v3s specialisation (userspace only)
│   └── salukiv3m.nix            # v3m specialisation (userspace only, dual NIC)
├── vms/
│   ├── common-admin-vm.nix      # Shared admin-vm config (built once)
│   ├── common-net-vm.nix        # Shared net-vm base config
│   └── net-vm-variants/
│       ├── salukiv3.nix          # v3 NIC match rule
│       ├── salukiv3s.nix         # v3s NIC match rule (same as v3)
│       └── salukiv3m.nix         # v3m dual-NIC match rules
└── docs/
    ├── SPECIALISATIONS.md        # Deep dive on specialisations + unified kernel
    ├── UNIFIED-KERNEL.md         # Kernel patch analysis + unified patch
    └── VM-FACTORING.md           # VM config analysis + factoring approach
```

## What this doesn't cover

This prototype runs on x86_64 with stand-in drivers. It doesn't test:

- **Real Jetson kernel patches** — the unified kernel uses `extraStructuredConfig` with generic x86 drivers as stand-ins for the actual PCF85263/ADS1015/ICM42600 configs.
- **MicroVM nesting** — the VM factoring strategy is verified by comparing derivation paths, not by running actual microvms inside the QEMU VM.
- **Flash pipeline** — Jetson images need a specific format. Specialisations produce bootloader entries, not flashable images.
- **Cross-compilation** — this builds natively on x86_64. Real fog-ghaf cross-compiles from x86_64 to aarch64.

For production implementation details, see the docs in `docs/`.

## Recommended adoption order

1. **Unified kernel** — standalone change, low risk, highest impact. Just merge the kernel patches and verify derivation paths match.
2. **VM factoring** — code organization improvement. Extract shared admin-vm/net-vm modules, replace inline definitions.
3. **Conditional module imports** — stop targets from pulling in modules they don't use (camera drivers, ethernet-switch config).
4. **Specialisations or `extendModules` pipeline** — the big architectural change. Evaluate whether specialisations or `extendModules` is more practical given the flash format constraints.
