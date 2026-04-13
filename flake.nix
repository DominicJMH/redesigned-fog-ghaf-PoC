# Self-contained flake for testing NixOS specialisations strategy
#
# Build the VM:  nix build .#vm
# Run the VM:    ./result/bin/run-specialisation-test-vm
#
# See docs/ for full documentation.
{
  description = "NixOS specialisations test prototype for fog-ghaf build deduplication";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-24.11";
  };

  outputs = { self, nixpkgs }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
  in {
    nixosConfigurations = {
      # ── Specialisations: Host system with per-target variants ───────────
      specialisation-test = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./default.nix ];
      };

      # ── VM factoring: Shared VM configurations ──────────────────────────
      # admin-vm: ONE shared config for all targets (built ONCE)
      admin-vm = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-admin-vm.nix ];
      };

      # net-vm: shared base + per-target NIC overlay
      net-vm-salukiv3 = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-net-vm.nix ./vms/net-vm-variants/salukiv3.nix ];
      };
      net-vm-salukiv3s = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-net-vm.nix ./vms/net-vm-variants/salukiv3s.nix ];
      };
      net-vm-salukiv3m = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-net-vm.nix ./vms/net-vm-variants/salukiv3m.nix ];
      };
    };

    packages.${system} = {
      vm = self.nixosConfigurations.specialisation-test.config.system.build.vm;
      default = self.packages.${system}.vm;
    };
  };
}
