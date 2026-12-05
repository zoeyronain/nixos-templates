# Proxmox LXC container (CT 814 "pihole" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <pihole-ip> on eth0, taken over from CT 116).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 814`
    manageHostName = true; # use networking.hostName = "pihole"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
