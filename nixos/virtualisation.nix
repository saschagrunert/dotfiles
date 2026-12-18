_: {
  virtualisation = {
    # Module enabled for config generation, service intentionally disabled
    cri-o.enable = true;

    libvirtd = {
      enable = true;
      qemu.swtpm.enable = true;
    };
    podman = {
      enable = true;
      dockerCompat = true;
      dockerSocket.enable = true;
      defaultNetwork.settings.dns_enabled = true;
      autoPrune.enable = true;
    };
  };

  systemd.services.crio.enable = false;

  # Routing and bridge filtering for containers, VMs and local Kubernetes
  # clusters. Rootless containers may bind ports from 80 on.
  boot = {
    kernelModules = [ "br_netfilter" ];
    kernel.sysctl = {
      "net.ipv4.conf.all.forwarding" = 1;
      "net.ipv4.conf.default.forwarding" = 1;
      "net.ipv6.conf.all.forwarding" = 1;
      "net.ipv6.conf.default.forwarding" = 1;
      "net.ipv4.ip_unprivileged_port_start" = 80;
      "net.bridge.bridge-nf-call-iptables" = 1;
      "net.bridge.bridge-nf-call-ip6tables" = 1;
    };
  };
}
