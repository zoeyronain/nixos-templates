# Sunshine: game-streaming host for Moonlight clients.
# Pair at https://<host>:47990 (first visit sets the web UI login), then add
# the host in Moonlight and enter the PIN it shows.
#
# The service is a systemd user unit tied to graphical-session.target, which a
# greeter-launched Hyprland never reaches, so hypr/config/autostart.lua starts
# it once the session environment is exported to systemd.
{config, ...}: {
  flake.modules.nixos.desktop = {
    services.sunshine = {
      enable = true;
      # KMS capture: grabs the whole output on amdgpu and NVIDIA alike,
      # without going through the screencast portal.
      capSysAdmin = true;
      # Forced: left on auto, Sunshine picks the screencast portal at login and pops up
      # the "Select what to share" dialog every time.
      settings.capture = "kms";
      # TCP 47984, 47989, 47990 (web UI), 48010; UDP 47998-48000, 48002, 48010.
      openFirewall = true;
    };

    # Virtual keyboard/mouse/gamepads ("virtualhid"): Sunshine runs as the
    # user and needs /dev/uinput, plus /dev/uhid for DS4/DS5 motion/touchpad.
    hardware.uinput.enable = true;
    # uhid is a module; until it loads, /dev/uhid is a root-only static node.
    boot.kernelModules = ["uhid"];
    users.users.${config.my.username}.extraGroups = [
      "uinput"
      "input"
    ];
    services.udev.extraRules = ''
      KERNEL=="uhid", GROUP="uinput", MODE="0660"
    '';
  };
}
