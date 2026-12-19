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
