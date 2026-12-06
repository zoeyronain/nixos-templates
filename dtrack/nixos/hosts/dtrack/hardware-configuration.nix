# Proxmox LXC container (CT 823 "dtrack" on pve): unprivileged, nesting=1, keyctl=1
# (podman needs both). Networking comes from the Proxmox container config
# (static <dtrack-ip> on eth0).
{modulesPath, ...}: {
  imports = [(modulesPath + "/virtualisation/proxmox-lxc.nix")];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 823`
    manageHostName = true; # use networking.hostName = "dtrack"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
