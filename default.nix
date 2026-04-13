# NixOS Build Deduplication Test Prototype
#
# Demonstrates Unified Kernel + Specialisations strategies
# working together from build-deduplication-analysis.md.
#
# Build: nix build .#vm
# Run:   ./result/bin/run-specialisation-base-vm
#
# Inside the VM:
#   show-variant              # see current variant + strategy status
#   verify-kernel-sharing     # prove all specialisations share one kernel
#   verify-closure-sharing    # measure closure overlap percentages
#
{ lib, pkgs, ... }: {

  imports = [
    ./unified-kernel.nix   # Unified kernel: one kernel for all targets
    ./verify-dedup.nix     # Verification scripts
  ];

  # ── Base System (shared across all specialisations) ─────────────────────
  # This simulates the ~95% of fog-ghaf config that is identical across
  # all hardware targets: orin.nix services, fog-common, fog-host, etc.

  networking.hostName = "specialisation-base";

  # Marker file proving base config is applied
  environment.etc."base-info".text = "This is the shared base system for all specialisations.\nAll specialisations inherit this config.\n";

  # Common packages (stand-in for fog-common systemPackages)
  environment.systemPackages = with pkgs; [
    vim
    htop
    tree
    curl
    jq
    iproute2
  ];

  # Mock fog-service (stand-in for the 13+ host services in orin.nix)
  systemd.services.fog-service-mock = {
    description = "Mock fog-service-host (simulates orin.nix services)";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.bash}/bin/bash -c 'echo fog-service-mock started at $(date) > /tmp/fog-service-status'";
    };
  };

  # Common networking (simulates foglan bridge setup)
  networking = {
    useNetworkd = true;
    firewall.enable = false;
    useDHCP = false;
  };

  # Enable SSH for VM access
  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "yes";
    settings.PermitEmptyPasswords = "yes";
  };

  # XFCE desktop environment
  services.xserver = {
    enable = true;
    desktopManager.xfce.enable = true;
    displayManager.lightdm.enable = true;
  };

  # Auto-login as test user
  services.displayManager.autoLogin = {
    enable = true;
    user = "test";
  };

  # Test user with sudo (for desktop login)
  users.users.test = {
    isNormalUser = true;
    password = "test";
    extraGroups = [ "wheel" ];
  };

  # Root user with no password (for terminal access)
  users.users.root.initialHashedPassword = "";
  security.sudo.wheelNeedsPassword = false;

  # ── Specialisations (per-target hardware deltas) ────────────────────────
  # Each specialisation imports a variant module that overrides only the
  # hardware-specific bits. The base closure is shared.

  specialisation = {
    salukiv3.configuration = {
      imports = [ ./variants/salukiv3.nix ];
    };

    salukiv3s.configuration = {
      imports = [ ./variants/salukiv3s.nix ];
    };

    salukiv3m.configuration = {
      imports = [ ./variants/salukiv3m.nix ];
    };
  };

  # ── VM support ──────────────────────────────────────────────────────────
  # QEMU settings for testing without real hardware

  virtualisation.vmVariant.virtualisation = {
    memorySize = 4096;
    cores = 4;
    graphics = true;
    resolution = { x = 1280; y = 800; };
  };

  # Required for NixOS to evaluate
  system.stateVersion = "24.11";
}
