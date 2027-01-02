# Proxmox LXC container (CT 827 "postgres" on pve): unprivileged, nesting=1
# Networking comes from the Proxmox container config
# (static <postgres-ip> on eth0).
{modulesPath, ...}: {
  imports = [(modulesPath + "/virtualisation/proxmox-lxc.nix")];

  proxmoxLXC = {
    privileged = false;
    manageNetwork = false; # keep using net0 from `pct config 827`
    manageHostName = true; # use networking.hostName = "postgres"
  };

  nixpkgs.hostPlatform = "x86_64-linux";
}
