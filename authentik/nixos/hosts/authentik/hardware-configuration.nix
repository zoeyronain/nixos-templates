# Proxmox LXC container (CT 805 "authentik" on pve): unprivileged, nesting=1, keyctl=1
# (podman needs both). Networking comes from the Proxmox container config
# (static <authentik-ip> on eth0, the IP the old CT 142 used).
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-lxc.nix") ];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 805`
    manageHostName = true; # use networking.hostName = "authentik"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
