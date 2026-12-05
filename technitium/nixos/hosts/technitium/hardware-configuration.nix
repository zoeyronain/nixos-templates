# Proxmox LXC container (CT 808 "technitium" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <technitium-ip> on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 808`
    manageHostName = true; # use networking.hostName = "technitium"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
