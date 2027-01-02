# The desktop's fixed address (site.ip.desktop, the one CachyOS used). The second address,
# site.ip.desktop-alt, stays as it was on CachyOS because Proxmox mounts the desktop's NFS
# shares by it. The addresses, gateway and DNS come from the private site repo.
#
# The profile has no interface name on purpose: the NIC is named after its PCI slot
# (it moves) and the machine has one wired NIC; Wi-Fi is not type "ethernet". The VM
# (`win11`) uses libvirt's NAT network, so no bridge is needed.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
in {
  configurations.nixos.desktop.module = {
    # The line loses 12 to 18 % of the large upload packets (measured 2027-01-02, from two machines).
    # `cubic` takes every loss for a full line and slows down to 3 Mbit/s; BBR measures the line instead:
    # 22 Mbit/s for the nightly backup. Harmless once the line is repaired.
    boot.kernelModules = ["tcp_bbr"];
    boot.kernel.sysctl."net.ipv4.tcp_congestion_control" = "bbr";

    networking.networkmanager.ensureProfiles.profiles.wired-static = {
      connection = {
        id = "wired-static";
        type = "ethernet";
        autoconnect-priority = 100;
      };
      ipv4 = {
        method = "manual";
        address1 = "${site.ip.desktop}/${toString site.lan.prefixLength},${site.lan.gateway}";
        address2 = "${site.ip.desktop-alt}/${toString site.lan.prefixLength}";
        dns = "${site.lan.dns};1.1.1.1;8.8.8.8;";
      };
      ipv6.method = "disabled";
    };
  };
}
