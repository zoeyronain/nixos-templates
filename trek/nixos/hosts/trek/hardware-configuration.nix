# Proxmox LXC container (CT 818 "trek" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <trek-ip> on eth0, taken over from CT 120).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 818`
    manageHostName = true; # use networking.hostName = "trek"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
