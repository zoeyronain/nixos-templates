{
  flake.modules.nixos.desktop = {pkgs, ...}: {
    environment.systemPackages = [pkgs.nemo-with-extensions];
    services.gvfs.enable = true; # trash, network mounts
  };

  flake.modules.homeManager.desktop = {
    xdg.mimeApps = {
      enable = true;
      defaultApplications."inode/directory" = "nemo.desktop";
    };
  };
}
