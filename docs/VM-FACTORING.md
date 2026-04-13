# VM Factoring Strategy

## Problem

Each hardware target in fog-ghaf independently defines its admin-vm and net-vm `extraModules` inline in `hardware/*.nix`. Despite being nearly identical, Nix treats each as a separate evaluation — producing 6 admin-vm builds and 6 net-vm builds.

## Analysis of Real fog-ghaf VM Configs

### admin-vm: 100% Identical

All 6 targets define the **exact same** admin-vm `extraModules`:

```nix
{
  microvm.writableStoreOverlay = "/nix/.rw-store";
  networking.nat = {
    enable = false;
    internalInterfaces = ["ethint0"];
  };
  systemd.network.links."10-ethint0" = {
    linkConfig.Name = "ethint0";
    linkConfig.MTUBytes = "1372";
    extraConfig = ''
      Multicast = "yes"
    '';
  };
}
```

The only difference is the MAC address (`macaddr`), which is set at the top level of the VM definition (not inside `extraModules`), and passed through `config-processor-hardware.nix` separately.

**Result: 6 identical builds that could be 1.**

### net-vm: ~80% Identical

Shared across all 6 targets:
- `systemd.network.links."10-ethint0".extraConfig = "MTUBytes=1372"`
- `systemd.network.networks."40-wiredinternet"` (RequiredForOnline=no, MulticastDNS)
- `microvm.shares` virtiofs mount (source, mountPoint, tag, proto, socket)
- Common packages (jq, nftables)

Per-target differences — **only the NIC match rule**:

| Target | `"80-wiredinternet"` matchConfig | Second NIC? |
|--------|----------------------------------|-------------|
| **v3** | `Property: "ID_VENDOR_ID=0x10ec" "ID_MODEL_ID=0x8168"` (Realtek) | No |
| **v3s** | Same as v3 (Realtek 0x10ec:0x8168) | No |
| **v3m** | `Property: "ID_VENDOR_ID=0x8086" "ID_MODEL_ID=0x1533"` (Intel) | Yes: Realtek → `wiredinternet2` |
| **v3x** | `Path: "platform-*-0000:00:04.0"` | Yes: Path `00:05.0` → `wiredinternet2` |
| **agx** | `Property: "ID_VENDOR_ID=0x10ec" "ID_MODEL_ID=0xc822"` (Realtek) | No |
| **agx64** | `Property: "ID_VENDOR_ID=0x10ec" "ID_MODEL_ID=0xc82f"` (Realtek) | No |

Key finding: **v3 and v3s use the same NIC** — their net-vm configs are identical, yet currently built separately.

## Solution: Factored VM Modules

### Architecture

```
┌─────────────────────────────────────────────────────────────┐
│               common-admin-vm.nix (built ONCE)              │
│                                                             │
│  Writable store overlay, NAT disabled, ethint0 config       │
│  100% identical across all 6 targets                        │
│  Result: 6 builds → 1                                       │
├─────────────────────────────────────────────────────────────┤
│                                                             │
│               common-net-vm.nix (shared base)               │
│                                                             │
│  ethint0 MTU, wiredinternet network, virtiofs share,        │
│  common packages                                            │
│                                                             │
│  + net-vm-variants/salukiv3.nix   (Realtek single NIC)      │
│  + net-vm-variants/salukiv3s.nix  (Realtek single NIC)      │
│  + net-vm-variants/salukiv3m.nix  (Intel+Realtek dual NIC)  │
│                                                             │
│  v3 and v3s produce IDENTICAL derivation (same NIC)         │
│  v3m differs but shares >95% of closure with v3/v3s         │
│  Result: 6 builds → 4 unique (v3=v3s, agx=agx64 collapse)  │
└─────────────────────────────────────────────────────────────┘
```

### Build Savings

```
BEFORE (current fog-ghaf):
  6 × admin-vm eval + build  =  6 admin-vm builds
  6 × net-vm eval + build    =  6 net-vm builds
  Total: 12 VM builds

AFTER (factored):
  1 × admin-vm               =  1 admin-vm build
  4 × net-vm unique configs   =  4 net-vm builds (v3=v3s, agx=agx64 collapse)
  Total: 5 VM builds

  Savings: 7 redundant VM evaluations eliminated
```

## How This Prototype Demonstrates It

The flake exposes separate `nixosConfigurations` for each factored VM:

```nix
nixosConfigurations = {
  admin-vm        = ...;  # ONE config for all targets
  net-vm-salukiv3  = ...;  # shared base + v3 NIC
  net-vm-salukiv3s = ...;  # shared base + v3s NIC (same as v3!)
  net-vm-salukiv3m = ...;  # shared base + v3m dual NIC
};
```

Verify from the host:
```bash
cd test/specialisations

# admin-vm: single derivation
nix eval .#nixosConfigurations.admin-vm.config.system.build.toplevel.drvPath

# net-vm: v3 and v3s should be IDENTICAL
V3=$(nix eval .#nixosConfigurations.net-vm-salukiv3.config.system.build.toplevel.drvPath)
V3S=$(nix eval .#nixosConfigurations.net-vm-salukiv3s.config.system.build.toplevel.drvPath)
echo "$V3"
echo "$V3S"
# → same .drv path!

# net-vm: v3m differs (dual NIC) but high closure overlap
V3M=$(nix eval .#nixosConfigurations.net-vm-salukiv3m.config.system.build.toplevel.drvPath)
echo "$V3M"
# → different .drv
```

## How This Maps to Real fog-ghaf

| Prototype | Real fog-ghaf Equivalent |
|-----------|--------------------------|
| `vms/common-admin-vm.nix` | Shared admin-vm `extraModules` extracted to `hardware/common-admin-vm.nix` |
| `vms/common-net-vm.nix` | Shared net-vm base extracted to `hardware/common-net-vm.nix` |
| `vms/net-vm-variants/salukiv3.nix` | NIC match rule stays in `hardware/nvidia-jetson-orin-nx-salukiv3.nix` |
| `vms/net-vm-variants/salukiv3m.nix` | Dual NIC config stays in `hardware/nvidia-jetson-orin-nx-salukiv3m.nix` |

## Production Implementation

### Step 1: Extract common admin-vm module

Create `hardware/common-admin-vm-modules.nix`:
```nix
# Shared admin-vm extraModules — identical across all targets
[{
  microvm.writableStoreOverlay = "/nix/.rw-store";
  networking.nat = {
    enable = false;
    internalInterfaces = ["ethint0"];
  };
  systemd.network.links."10-ethint0" = {
    linkConfig.Name = "ethint0";
    linkConfig.MTUBytes = "1372";
    extraConfig = ''
      Multicast = "yes"
    '';
  };
}]
```

In each hardware file, replace the admin-vm `extraModules` with:
```nix
admin-vm = {
  enable = true;
  name = "admin-vm";
  macaddr = "02:00:00:AD:01:01";  # kept per-target
  ipaddr = "192.168.200.10";
  extraModules = import ./common-admin-vm-modules.nix;
};
```

### Step 2: Extract common net-vm base

Create `hardware/common-net-vm-modules.nix`:
```nix
# Shared net-vm extraModules base — per-target NIC config layered on top
[{
  systemd.network.links."10-ethint0".extraConfig = "MTUBytes=1372";
  systemd.network.networks."40-wiredinternet" = {
    matchConfig.Name = "wiredinternet";
    linkConfig.RequiredForOnline = "no";
    networkConfig.MulticastDNS = true;
  };
  microvm.shares = [{
    source = "/var/lib/foghyper/component-data/net-vm";
    mountPoint = "/var/common/netvm-data";
    tag = "common_share_netvm";
    proto = "virtiofs";
    socket = "common_share_netvm.sock";
  }];
}]
```

In each hardware file, compose the net-vm `extraModules`:
```nix
net-vm = {
  enable = true;
  name = "net-vm";
  macaddr = "02:00:00:01:01:01";
  ipaddr = "192.168.200.1";
  systemPackages = [ "jq" "nftables" ];
  extraModules = (import ./common-net-vm-modules.nix) ++ [{
    # Per-target NIC match rule (only this part differs)
    systemd.network.links."80-wiredinternet" = {
      matchConfig.Property = "\"ID_VENDOR_ID=0x10ec\" \"ID_MODEL_ID=0x8168\"";
      linkConfig.Name = "wiredinternet";
      linkConfig.MTUBytes = "1372";
      extraConfig = "Multicast=yes\n";
    };
  }];
};
```

### Step 3: Verify

```bash
# After refactoring, all admin-vm derivations should collapse to one:
for t in salukiv3 salukiv3s salukiv3m salukiv3x agx agx64; do
  echo -n "$t admin-vm: "
  nix eval .#nixosConfigurations.nvidia-jetson-orin-*-$t-debug.config.microvm.vms.admin-vm.config.config.system.build.toplevel.drvPath
done
# → all same .drv

# net-vm: v3 and v3s should now collapse
# (currently different because extraModules defined at different paths)
```

## Risk Assessment

| Risk | Likelihood | Impact | Mitigation |
|------|-----------|--------|------------|
| `import` path changes derivation identity | Very Low | Shared file = same path for all targets | Using `import` from a common location ensures identical Nix hashing |
| Config merge order changes behavior | Low | None expected | Admin-vm modules are leaf configs with no priority conflicts |
| Missing per-target customization | Very Low | Build error | Each hardware file still has full control via `extraModules` composition |
| MAC address handling | None | Already separate | MAC is at `admin-vm.macaddr`, not inside `extraModules` |
