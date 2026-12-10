# Left-button debounce for the Logitech G903 (worn switch: double clicks, dropped
# drags). The filter is in ./_g903-debounce.py. udev starts one instance whenever the
# mouse appears, through the LIGHTSPEED receiver (c539) or its cable (c091), and
# systemd stops it when the mouse goes away (unplugged, or handed to the VM).
{
  flake.modules.nixos.desktop = {pkgs, ...}: let
    debounce =
      pkgs.writers.writePython3Bin "g903-debounce" {
        libraries = [pkgs.python3Packages.evdev];
      }
      (builtins.readFile ./_g903-debounce.py);
  in {
    hardware.uinput.enable = true;

    services.udev.extraRules = ''
      SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_INPUT_MOUSE}=="1", ENV{ID_VENDOR_ID}=="046d", ENV{ID_MODEL_ID}=="c539|c091", TAG+="systemd", ENV{SYSTEMD_WANTS}+="g903-debounce@%k.service"
    '';

    systemd.services."g903-debounce@" = {
      description = "Debounce the left button of the G903 on %i";
      bindsTo = ["dev-input-%i.device"];
      after = ["dev-input-%i.device"];
      serviceConfig = {
        ExecStart = "${debounce}/bin/g903-debounce /dev/input/%i";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
