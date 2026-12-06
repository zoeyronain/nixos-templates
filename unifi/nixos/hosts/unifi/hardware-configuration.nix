# Proxmox LXC container (CT 822 "unifi" on pve): unprivileged, nesting=1.
# Networking comes from the Proxmox container config (static <unifi-ip> on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 822`
    manageHostName = true; # use networking.hostName = "unifi"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
