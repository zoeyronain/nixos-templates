# Proxmox LXC container (CT 815 "thelounge" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <thelounge-ip> on eth0, taken over from CT 105).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 815`
    manageHostName = true; # use networking.hostName = "thelounge"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
