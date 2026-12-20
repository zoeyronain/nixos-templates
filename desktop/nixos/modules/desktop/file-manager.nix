{
  flake.modules.nixos.desktop = {pkgs, ...}: {
    environment.systemPackages = [pkgs.nemo-with-extensions];
    services.gvfs.enable = true; # trash, network mounts
  };

  flake.modules.homeManager.desktop = {
    xdg.mimeApps = {
      enable = true;
      # Folders open in Luciole (modules/apps/luciole.nix); Nemo stays installed.
      defaultApplications."inode/directory" = "dev.noctalia.luciole.desktop";
    };
  };
}
