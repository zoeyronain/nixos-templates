# Proxmox LXC container (CT 826 "forgejo" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config (static <forgejo-ip> on eth0).
{modulesPath, ...}: {
  imports = [(modulesPath + "/virtualisation/proxmox-lxc.nix")];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 826`
    manageHostName = true; # use networking.hostName = "forgejo"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
