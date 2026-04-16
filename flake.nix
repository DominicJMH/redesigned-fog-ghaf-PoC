# Self-contained flake for testing NixOS specialisations strategy
#
# Build the VM:  nix build .#vm
# Run the VM:    ./result/bin/run-specialisation-base-vm
#
# See docs/ for full documentation.
{
  description = "NixOS specialisations test prototype for fog-ghaf build deduplication";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-24.11";
  };

  outputs = { self, nixpkgs }: let
    supportedSystems = [ "x86_64-linux" "aarch64-linux" ];

    # Generate nixosConfigurations for a given system.
    # x86_64 configs have no suffix; aarch64 configs get "-aarch64".
    mkConfigs = system: let
      suffix = if system == "x86_64-linux" then "" else "-aarch64";
    in {
      # ── Specialisations: Host system with per-target variants ───────────
      "specialisation-test${suffix}" = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./base.nix ];
      };

      # ── VM factoring: Shared VM configurations ──────────────────────────
      "admin-vm${suffix}" = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-admin-vm.nix ];
      };

      "net-vm-salukiv3${suffix}" = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-net-vm.nix ./vms/net-vm-variants/salukiv3.nix ];
      };
      "net-vm-salukiv3s${suffix}" = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-net-vm.nix ./vms/net-vm-variants/salukiv3s.nix ];
      };
      "net-vm-salukiv3m${suffix}" = nixpkgs.lib.nixosSystem {
        inherit system;
        modules = [ ./vms/common-net-vm.nix ./vms/net-vm-variants/salukiv3m.nix ];
      };
    };
  in {
    nixosConfigurations = builtins.foldl'
      (acc: system: acc // mkConfigs system)
      {}
      supportedSystems;

    packages = nixpkgs.lib.genAttrs supportedSystems (system: let
      suffix = if system == "x86_64-linux" then "" else "-aarch64";
    in {
      vm = self.nixosConfigurations."specialisation-test${suffix}".config.system.build.vm;
      default = self.packages.${system}.vm;
    });
  };
}
