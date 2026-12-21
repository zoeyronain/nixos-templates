# Docker for development (images, compose stacks, kind/k3d clusters).
# The daemon is socket-activated: it starts on the first `docker` command, not at boot.
# Membership in the `docker` group is root-equivalent on this machine.
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.dev = {
    virtualisation.docker = {
      enable = true;
      enableOnBoot = false;
      # /var/lib is btrfs; overlay2 works there and avoids a btrfs subvolume per layer.
      storageDriver = "overlay2";
      autoPrune = {
        enable = true;
        dates = "weekly";
      };
    };

    # `docker compose` is the plugin bundled with the docker package.
    users.users.${username}.extraGroups = ["docker"];
  };
}
