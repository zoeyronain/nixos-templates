# Proxmox LXC container (CT 804 "nextcloud" on pve): unprivileged, nesting=1.
# Networking comes from the Proxmox container config (static <nextcloud-ip> on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 804`
    manageHostName = true; # use networking.hostName = "nextcloud"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
