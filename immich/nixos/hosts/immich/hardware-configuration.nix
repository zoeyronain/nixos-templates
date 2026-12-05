# Proxmox LXC container (CT 811 "immich" on pve): unprivileged, nesting=1.
# Networking comes from the Proxmox container config
# (static <immich-ip> on eth0, taken over from VM 113).
#
# Set in `pct config 811`, not here:
#   mp0: /mnt/10tb/immich,mp=/data
#     The photo library. /data is the path the old Docker container used, so the
#     asset paths stored in the database are unchanged. On the host the directory
#     is owned by 102283:102283 (= immich 2283 inside the CT, default uid shift
#     100000), mode 0700, with the inherited ACLs removed.
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 811`
    manageHostName = true; # use networking.hostName = "immich"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
