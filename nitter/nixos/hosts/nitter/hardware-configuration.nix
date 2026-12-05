# Proxmox LXC container (CT 810 "nitter" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <nitter-ip> on eth0, taken over from CT 109).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 810`
    manageHostName = true; # use networking.hostName = "nitter"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
