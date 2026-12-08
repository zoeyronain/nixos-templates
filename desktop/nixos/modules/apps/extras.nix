# Desktop apps: Bitwarden, YouTube Music (ytmdesktop) and OpenLinkHub (Corsair
# AIO/hub control; run `OpenLinkHub`, UI on http://127.0.0.1:27003).
{
  flake.modules.nixos.desktop = {pkgs, ...}: {
    # The package ships the udev rules that let it talk to the Corsair devices.
    services.udev.packages = [pkgs.openlinkhub];
  };

  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = with pkgs; [
      bitwarden-desktop
      ytmdesktop
      openlinkhub
    ];
  };
}
