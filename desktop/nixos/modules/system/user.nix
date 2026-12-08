# The primary user. Other features add groups, e.g. gaming adds "gamemode".
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.base = {
    users.users.${username} = {
      isNormalUser = true;
      description = username;
      extraGroups = [
        "wheel"
        "networkmanager"
        "video"
        "audio"
        "input"
      ];
    };

    # sudo without a password for wheel (also lets nixos-rebuild --target-host
    # activate over SSH unattended). SSH stays key-only, see ssh.nix.
    security.sudo.wheelNeedsPassword = false;
  };
}
