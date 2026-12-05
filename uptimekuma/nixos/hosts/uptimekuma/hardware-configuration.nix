# Proxmox LXC container (CT 807 "uptimekuma" on pve): unprivileged, nesting=1, keyctl=1
# Networking comes from the Proxmox container config
# (static <uptimekuma-ip> on eth0, the IP the old CT 122 used).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 807`
    manageHostName = true; # use networking.hostName = "uptimekuma"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
