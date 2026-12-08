# Home Manager as a NixOS module. HM aspects reach the user through
# lib/home-manager-aspects.nix, so no file needs to touch home-manager.users.
{
  config,
  inputs,
  lib,
  ...
}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.base = {
    imports = [inputs.home-manager.nixosModules.home-manager];

    home-manager = {
      useGlobalPkgs = true;
      useUserPackages = true;
      backupFileExtension = "hm-bak";
      users.${username} = {};
    };
  };

  flake.modules.homeManager.base = {
    home.username = lib.mkDefault username;
    home.homeDirectory = lib.mkDefault "/home/${username}";
    home.stateVersion = "26.05";
    programs.home-manager.enable = true;
  };
}
