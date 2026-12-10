# Desktop apps: Bitwarden, YouTube Music (ytmdesktop) and OpenLinkHub (Corsair
# AIO/hub control; UI on http://127.0.0.1:27003).
#
# OpenLinkHub runs as a user service. It keeps its config.json and database/ in its
# working directory, which the Nix store can't provide (read-only), so the service
# works in ~/.local/state/OpenLinkHub: static/ and web/ are linked from the package,
# database/ is copied once, and config.json gets `enableHwmon` so the Corsair
# temperatures and fan/pump speeds show up in `sensors` through the uhwmon module.
{
  flake.modules.nixos.desktop = {pkgs, ...}: {
    # The package ships the udev rules that let it talk to the Corsair devices.
    services.udev.packages = [pkgs.openlinkhub];

    # Mouse DPI/buttons (Logitech G903 etc.): ratbagd talks to the mouse, Piper is the
    # GUI. The DPI is stored in the mouse, so it also applies in Windows and the VM.
    services.ratbagd.enable = true;

    # KDE Connect (phone link): installs it and opens its ports (1714-1764, TCP and UDP).
    # The daemon and tray indicator are started per user, below.
    programs.kdeconnect.enable = true;
    environment.systemPackages = [pkgs.piper];
  };

  flake.modules.homeManager.desktop = {pkgs, ...}: let
    prepare = pkgs.writeShellScript "openlinkhub-prepare" ''
      set -eu
      app=${pkgs.openlinkhub}/opt/OpenLinkHub
      ln -sfn "$app/static" static
      ln -sfn "$app/web" web
      [ -e database ] || { cp -r "$app/database" database; chmod -R u+w database; }
      # Set enableHwmon, keeping whatever else is in config.json. OpenLinkHub fills in
      # most missing settings itself, but not the web UI's: without them it logs "REST
      # server is disabled" and exits. Those are only added where absent.
      [ -s config.json ] || echo '{}' > config.json
      ${pkgs.jq}/bin/jq '{listenPort: 27003, listenAddress: "127.0.0.1", frontend: true} + . | .enableHwmon = true' config.json > config.json.new
      mv config.json.new config.json
    '';
  in {
    services.kdeconnect = {
      enable = true;
      indicator = true;
    };

    home.packages = with pkgs; [
      bitwarden-desktop
      ytmdesktop
      openlinkhub
    ];

    systemd.user.services.openlinkhub = {
      Unit.Description = "OpenLinkHub (Corsair device control)";
      Service = {
        StateDirectory = "OpenLinkHub";
        WorkingDirectory = "%S/OpenLinkHub";
        ExecStartPre = prepare;
        ExecStart = "${pkgs.openlinkhub}/bin/OpenLinkHub";
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy = ["default.target"];
    };
  };
}
