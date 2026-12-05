# Proxmox LXC container (CT <vmid> "elasticsearch" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <elasticsearch-ip> on eth0).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config <vmid>`
    manageHostName = true; # use networking.hostName = "elasticsearch"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
