# Proxmox LXC container (CT 809 "media" on pve): unprivileged, nesting=1.
# Networking comes from the Proxmox container config (static <media-ip> on eth0).
#
# Set in `pct config 809`, not here:
#   iGPU (AMD Radeon, Granite Ridge) passed through as devices, owned by NixOS's
#   fixed group ids so the render/video groups below match:
#     dev0: /dev/dri/renderD128,gid=303,mode=0660   (render)
#     dev1: /dev/dri/card1,gid=26,mode=0660          (video)
#     dev2: /dev/kfd,gid=303,mode=0660               (render; ROCm/OpenCL tone mapping)
#   Bind mounts from the host's 10 TB disk (the old Plex/Jellyfin paths are kept so
#   libraries, metadata and watch history carry over unchanged):
#     mp0: /mnt/10tb               -> /mnt/10tb
#     mp1: /mnt/10tb/Jellyfin      -> /mnt/media
#     mp2: /mnt/10tb/porn          -> /mnt/porn
#     mp3: /mnt/10tb/Music         -> /mnt/music
#     mp4: /mnt/10tb/Jellyfin/Misc -> /mnt/misc
#   gid 1000 mapped 1:1 to the host's `zoey` group (owner of /mnt/10tb; needs
#   root:1000:1 in the host's /etc/subgid, which is present); uids stay shifted:
#     lxc.idmap: u 0 100000 65536
#     lxc.idmap: g 0 100000 1000
#     lxc.idmap: g 1000 1000 1
#     lxc.idmap: g 1001 101001 64535
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 809`
    manageHostName = true; # use networking.hostName = "media"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
