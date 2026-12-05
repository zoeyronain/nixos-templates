# Proxmox LXC container (CT 801 "edge" on pve): unprivileged, nesting=1.
# Networking comes from the Proxmox container config (systemd-networkd; static <edge-ip>/24 on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 801`
    manageHostName = true; # use networking.hostName = "edge"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
