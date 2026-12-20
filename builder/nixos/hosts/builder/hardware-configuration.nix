# Proxmox LXC container (CT 825 "builder" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <builder-ip> on eth0).
{modulesPath, ...}: {
  imports = [(modulesPath + "/virtualisation/proxmox-lxc.nix")];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 825`
    manageHostName = true; # use networking.hostName = "builder"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
