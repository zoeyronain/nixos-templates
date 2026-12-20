# Gearshift: settings for Logitech G mice, keyboards and headsets (see
# ../apps/_gearshift.nix). `gearshiftd` runs as a user service and talks to the devices
# over /dev/hidraw; the package's udev rule gives the logged-in user access to them and
# to /dev/uinput. Profiles are in ~/.config/gearshift.
# Lighting is left to OpenRGB: the service runs with --no-lighting, so the LED settings
# in Gearshift do nothing. Don't run Solaar or Piper on the same devices either.
{
  flake.modules.nixos.desktop = {pkgs, ...}: let
    gearshift = pkgs.callPackage ../apps/_gearshift.nix {};
    # Wait (at most 20 s) for the debounced mouse node, so the button hook does not
    # race the debounce filter at login. Without the mouse (unplugged, handed to the
    # VM) the service starts anyway after the timeout.
    waitForDebounce = pkgs.writeShellScript "gearshift-wait-debounce" ''
      for _ in $(${pkgs.coreutils}/bin/seq 40); do
        ${pkgs.gnugrep}/bin/grep -q 'Name="G903 Debounced"' /proc/bus/input/devices && exit 0
        ${pkgs.coreutils}/bin/sleep 0.5
      done
      exit 0
    '';
  in {
    environment.systemPackages = [gearshift];
    services.udev.packages = [gearshift];
    hardware.uinput.enable = true;

    systemd.user.services.gearshiftd = {
      description = "Gearshift - Logitech G device service";
      wantedBy = ["graphical-session.target"];
      after = ["graphical-session.target"];
      serviceConfig = {
        ExecStartPre = "${waitForDebounce}";
        # The G903 debounce filter (g903-debounce.nix) grabs the mouse and re-emits it as
        # "G903 Debounced", so button assignments hook that node instead.
        ExecStart = "${gearshift}/bin/gearshiftd --no-lighting --evdev-proxy \"Logitech G903 LS=G903 Debounced\"";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
