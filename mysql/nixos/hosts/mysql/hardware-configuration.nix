# Proxmox LXC container (CT 820 "mysql" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <mysql-ip> on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 820`
    manageHostName = true; # use networking.hostName = "mysql"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
