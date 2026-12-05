# Proxmox LXC container (CT 821 "cache" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <cache-ip> on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 821`
    manageHostName = true; # use networking.hostName = "cache"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
