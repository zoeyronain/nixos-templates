# Incus (system containers + VMs) with the web UI on https://<host>:8443.
#
#   package   incus-lts (module default; LTS branch). For feature releases set
#             virtualisation.incus.package = pkgs.incus;
#   ui        incus-ui-canonical, served by incusd itself on core.https_address.
#             Log in with a browser client certificate: see README ("Web UI").
#   storage   pool `default`, btrfs on a sparse loop file in /var/lib/incus (fast
#             snapshots/clones, quotas). For real use, give it its own disk:
#             config.source = "/dev/disk/by-id/..." (preseed won't move a pool, so
#             decide before first boot or recreate it).
#   networks  incusbr0: NAT bridge 10.100.0.1/24 for instances (profile `default`);
#             br0: the LAN bridge from hosts/incus (profile `lan`, instances get LAN
#             addresses from the router/DHCP).
#
# Preseed runs at every boot/switch: it creates or updates these entities but never
# deletes anything created by hand or in the UI.
{ ... }:
{
  virtualisation.incus = {
    enable = true;
    ui.enable = true;

    preseed = {
      config = {
        "core.https_address" = ":8443";
        # Cache downloaded images 10 days, refresh every 6 h (defaults, explicit).
        "images.remote_cache_expiry" = "10";
        "images.auto_update_interval" = "6";
      };

      networks = [
        {
          name = "incusbr0";
          type = "bridge";
          config = {
            "ipv4.address" = "10.100.0.1/24";
            "ipv4.nat" = "true";
            "ipv6.address" = "none";
          };
        }
      ];

      storage_pools = [
        {
          name = "default";
          driver = "btrfs";
          config.size = "100GiB"; # sparse loop file; only used space counts
        }
      ];

      profiles = [
        {
          name = "default";
          description = "NAT network (incusbr0) + default pool";
          devices = {
            eth0 = {
              name = "eth0";
              network = "incusbr0";
              type = "nic";
            };
            root = {
              path = "/";
              pool = "default";
              size = "20GiB";
              type = "disk";
            };
          };
        }
        {
          name = "lan";
          description = "Directly on the LAN (bridged to br0), DHCP from the router";
          devices = {
            eth0 = {
              name = "eth0";
              nictype = "bridged";
              parent = "br0";
              type = "nic";
            };
            root = {
              path = "/";
              pool = "default";
              size = "20GiB";
              type = "disk";
            };
          };
        }
      ];
    };
  };

  # Incus manages its own nftables rules (NAT, bridge filtering) and needs nftables;
  # the host firewall is firewalld on top (modules/firewall.nix), with incusbr0 in its
  # trusted zone.
  networking.nftables.enable = true;
  networking.firewall = {
    allowedTCPPorts = [ 8443 ]; # API + web UI (client-certificate auth)
    # Instances on incusbr0 need the host's DHCP/DNS (dnsmasq run by Incus).
    trustedInterfaces = [ "incusbr0" ];
  };

  # Incus VMs: KVM + vhost for virtio networking.
  boot.kernelModules = [
    "kvm-intel"
    "kvm-amd"
    "vhost_vsock"
    "vhost_net"
  ];
}
