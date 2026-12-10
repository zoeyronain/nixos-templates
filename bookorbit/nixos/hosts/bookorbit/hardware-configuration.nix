# Proxmox LXC container (CT 824 "bookorbit" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <bookorbit-ip> on eth0, taken over from CT 175).
#
# Set in `pct config 824`, not here (scripts/migrate-bookorbit.sh mounts):
#   mp0: /mnt/10tb/books -> /books
#   gid 1000 mapped 1:1 to the host's group owning the books (as CT 809 does):
#     lxc.idmap: u 0 100000 65536
#     lxc.idmap: g 0 100000 1000
#     lxc.idmap: g 1000 1000 1
#     lxc.idmap: g 1001 101001 64535
{modulesPath, ...}: {
  imports = [(modulesPath + "/virtualisation/proxmox-lxc.nix")];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 824`
    manageHostName = true; # use networking.hostName = "bookorbit"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
