# Net-vm NIC config for Saluki v3 (and v3s — same Realtek NIC)
#
# Real v3/v3s: Realtek RTL8168 (vendor 0x10ec, device 0x8168)
# Single NIC
#
# v3 and v3s use the same NIC, so their net-vm configs should be
# IDENTICAL — producing the same derivation and eliminating one
# redundant build.
{
  # NIC match rule (Realtek RTL8168 — same for v3 and v3s)
  systemd.network.links."80-wiredinternet" = {
    matchConfig.Driver = "virtio_net";
    linkConfig.Name = "wiredinternet";
    linkConfig.MTUBytes = "1372";
    extraConfig = ''
      Multicast=yes
    '';
  };

  environment.etc."net-vm-variant".text = ''
    Net-VM NIC config: Realtek RTL8168 (0x10ec:0x8168)
    NICs: 1 (single)
    Used by: salukiv3, salukiv3s (identical config)
  '';
}
