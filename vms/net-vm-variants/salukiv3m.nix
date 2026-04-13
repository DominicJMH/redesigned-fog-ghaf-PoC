# Net-vm NIC config for Saluki v3m
#
# Real v3m: dual NIC
#   - Primary:   Intel I210 (vendor 0x8086, device 0x1533) → wiredinternet
#   - Secondary: Realtek RTL8168 (vendor 0x10ec, device 0x8168) → wiredinternet2
#
# This is the most complex net-vm variant — it adds a second NIC
# and a second network config. Still, it shares >95% of the base closure.
{
  # Primary NIC (Intel — different from v3/v3s which use Realtek)
  systemd.network.links."80-wiredinternet" = {
    # Intel I210 Gigabit
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet";
    linkConfig.MACAddressPolicy = "random";
    linkConfig.MTUBytes = "1372";
    extraConfig = ''
      Multicast=yes
    '';
  };

  # Secondary NIC (unique to v3m — dual NIC config)
  systemd.network.links."81-wiredinternet2" = {
    # Realtek RTL8168 (FC ethernet)
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet2";
    linkConfig.MTUBytes = "1372";
    extraConfig = ''
      Multicast=yes
    '';
  };

  # Network config for second NIC
  systemd.network.networks."41-wiredinternet2" = {
    matchConfig.Name = "wiredinternet2";
    linkConfig.RequiredForOnline = "no";
    networkConfig = {
      MulticastDNS = true;
    };
  };

  environment.etc."net-vm-variant".text = ''
    Net-VM target: salukiv3m
    NIC 1: Intel I210 (0x8086:0x1533) → wiredinternet
    NIC 2: Realtek RTL8168 (0x10ec:0x8168) → wiredinternet2
    NICs: 2 (dual)
    Match: vendor:device ID
  '';
}
