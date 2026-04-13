# Verification tools for deduplication strategies
#
# Adds scripts to the VM that let you verify kernel sharing,
# closure overlap between specialisations, and VM factoring.
#
{ pkgs, ... }: {
  environment.systemPackages = [
    # Script to verify all specialisations share the same kernel
    (pkgs.writeShellScriptBin "verify-kernel-sharing" ''
      echo "=== Kernel Deduplication Verification (Unified Kernel) ==="
      echo ""
      echo "Current kernel: $(uname -r)"
      echo "Kernel path:    $(readlink -f /run/current-system/kernel)"
      echo ""

      BASE_KERNEL=$(readlink -f /run/current-system/kernel)
      ALL_SAME=true

      for spec in /run/current-system/specialisation/*/; do
        name=$(basename "$spec")
        spec_kernel=$(readlink -f "$spec/kernel")
        if [ "$BASE_KERNEL" = "$spec_kernel" ]; then
          echo "[OK]   $name kernel == base kernel"
        else
          echo "[DIFF] $name kernel != base kernel"
          echo "       base: $BASE_KERNEL"
          echo "       spec: $spec_kernel"
          ALL_SAME=false
        fi
      done

      echo ""
      if $ALL_SAME; then
        echo "RESULT: All specialisations share the same kernel derivation."
        echo "        Unified kernel strategy is working correctly."
      else
        echo "RESULT: Some specialisations have different kernels."
        echo "        Kernel deduplication is NOT fully working."
      fi
    '')

    # Script to compare closure sizes between base and specialisations
    (pkgs.writeShellScriptBin "verify-closure-sharing" ''
      echo "=== Closure Sharing Verification (Specialisations) ==="
      echo ""

      BASE="/run/current-system"
      echo "Base system:"
      echo "  Path: $BASE"
      echo "  Closure size: $(nix path-info -rSh "$BASE" 2>/dev/null | tail -1 || echo 'N/A (nix not available)')"
      echo ""

      for spec in "$BASE"/specialisation/*/; do
        name=$(basename "$spec")
        echo "Specialisation: $name"
        echo "  Path: $spec"
        echo "  Closure size: $(nix path-info -rSh "$spec" 2>/dev/null | tail -1 || echo 'N/A')"

        # Count shared vs unique store paths
        if command -v nix &>/dev/null; then
          base_paths=$(nix path-info -r "$BASE" 2>/dev/null | sort)
          spec_paths=$(nix path-info -r "$spec" 2>/dev/null | sort)
          shared=$(comm -12 <(echo "$base_paths") <(echo "$spec_paths") | wc -l)
          base_only=$(comm -23 <(echo "$base_paths") <(echo "$spec_paths") | wc -l)
          spec_only=$(comm -13 <(echo "$base_paths") <(echo "$spec_paths") | wc -l)
          total_base=$(echo "$base_paths" | wc -l)
          total_spec=$(echo "$spec_paths" | wc -l)
          pct=$((shared * 100 / total_spec))
          echo "  Shared paths:      $shared"
          echo "  Base-only paths:   $base_only"
          echo "  Spec-only paths:   $spec_only"
          echo "  Overlap:           $pct%"
        fi
        echo ""
      done

      echo "EXPECTED: >95% overlap between base and each specialisation."
      echo "The spec-only paths should be minimal (just etc, system units, hostname)."
    '')

    # Script to verify VM factoring
    (pkgs.writeShellScriptBin "verify-vm-sharing" ''
      echo "=== VM Factoring Verification ==="
      echo ""
      echo "This script verifies that factored VM configs produce"
      echo "shared derivations, reducing redundant builds."
      echo ""
      echo "NOTE: Run this from the HOST (outside the VM), in test/specialisations/"
      echo "      Or use the host-side commands below."
      echo ""

      echo "─── admin-vm: should be ONE derivation for all targets ───"
      echo ""
      echo "  nix eval .#nixosConfigurations.admin-vm.config.system.build.toplevel.drvPath"
      echo ""
      echo "  Since admin-vm config is identical across all 6 hardware targets,"
      echo "  there is only ONE nixosConfiguration. No per-target variants needed."
      echo "  Result: 6 admin-vm builds → 1."
      echo ""

      echo "─── net-vm: v3 and v3s should produce IDENTICAL derivations ───"
      echo ""
      echo "  # These two should output the SAME .drv path:"
      echo "  nix eval .#nixosConfigurations.net-vm-salukiv3.config.system.build.toplevel.drvPath"
      echo "  nix eval .#nixosConfigurations.net-vm-salukiv3s.config.system.build.toplevel.drvPath"
      echo ""
      echo "  v3 and v3s use the same Realtek NIC, so their net-vm configs are identical."
      echo "  With factoring: 2 builds → 1."
      echo ""

      echo "─── net-vm: v3m differs but shares >95% of closure ───"
      echo ""
      echo "  # This will be a DIFFERENT .drv (dual NIC config):"
      echo "  nix eval .#nixosConfigurations.net-vm-salukiv3m.config.system.build.toplevel.drvPath"
      echo ""
      echo "  # Measure overlap:"
      echo "  nix path-info -r .#nixosConfigurations.net-vm-salukiv3.config.system.build.toplevel | sort > /tmp/nv3"
      echo "  nix path-info -r .#nixosConfigurations.net-vm-salukiv3m.config.system.build.toplevel | sort > /tmp/nv3m"
      echo "  comm -12 /tmp/nv3 /tmp/nv3m | wc -l  # shared"
      echo "  comm -13 /tmp/nv3 /tmp/nv3m | wc -l  # v3m-only (expect <5)"
      echo ""

      echo "─── Quick verification (run from host in test/specialisations/) ───"
      echo ""
      echo "  # Copy-paste this block into a terminal on the host:"
      echo "  cd test/specialisations"
      echo "  ADM=\$(nix eval .#nixosConfigurations.admin-vm.config.system.build.toplevel.drvPath)"
      echo "  V3=\$(nix eval .#nixosConfigurations.net-vm-salukiv3.config.system.build.toplevel.drvPath)"
      echo "  V3S=\$(nix eval .#nixosConfigurations.net-vm-salukiv3s.config.system.build.toplevel.drvPath)"
      echo "  V3M=\$(nix eval .#nixosConfigurations.net-vm-salukiv3m.config.system.build.toplevel.drvPath)"
      echo "  echo admin-vm: \$ADM"
      echo "  echo net-vm v3: \$V3"
      echo "  echo net-vm v3s: \$V3S"
      echo "  echo net-vm v3m: \$V3M"
      echo "  # v3 and v3s should match; v3m should differ"
    '')

    # Quick status script
    (pkgs.writeShellScriptBin "show-variant" ''
      echo "=== Current System Variant ==="
      echo ""
      echo "Hostname:       $(hostname)"
      echo "Kernel:         $(uname -r)"
      echo ""

      if [ -f /etc/variant-info ]; then
        cat /etc/variant-info
      else
        echo "Running: BASE system (no specialisation active)"
      fi

      echo ""
      if [ -f /etc/base-info ]; then
        echo "Base config:    present (shared config is applied)"
      fi
      if [ -f /etc/kernel-info ]; then
        echo "Unified kernel: present"
      fi
      echo "VM factoring:   configured (verify from host with verify-vm-sharing)"

      echo ""
      echo "Available specialisations:"
      for spec in /run/current-system/specialisation/*/; do
        echo "  - $(basename "$spec")"
      done

      echo ""
      echo "Active strategies:"
      echo "  1. Unified Kernel  — all variants share one kernel build"
      echo "  2. VM Factoring    — admin-vm built once, net-vm shares base"
      echo "  3. Specialisations — one base system, per-target deltas"
      echo ""
      echo "Verification commands:"
      echo "  verify-kernel-sharing   — unified kernel (run inside VM)"
      echo "  verify-closure-sharing  — specialisations (run inside VM)"
      echo "  verify-vm-sharing       — VM factoring (instructions for host)"
      echo ""
      echo "Switch with: /run/current-system/specialisation/<name>/bin/switch-to-configuration switch"
    '')
  ];
}
