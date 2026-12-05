# Proxmox LXC container (CT 817 "bookstack" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <bookstack-ip> on eth0, taken over from CT 125).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 817`
    manageHostName = true; # use networking.hostName = "bookstack"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
