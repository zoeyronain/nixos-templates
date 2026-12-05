# Proxmox LXC container (CT 806 "twingate-connector" on pve): unprivileged, nesting=1, keyctl=1
# Networking comes from the Proxmox container config
# (static <twingate-connector-ip> on eth0, the IP the old CT 114 used).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 806`
    manageHostName = true; # use networking.hostName = "twingate-connector"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
