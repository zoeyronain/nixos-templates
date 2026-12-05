# Proxmox LXC container (CT 803 "monitoring" on pve): unprivileged, nesting=1.
# Networking comes from the Proxmox container config (static <monitoring-ip> on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 803`
    manageHostName = true; # use networking.hostName = "monitoring"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
