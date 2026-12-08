-- Auto-start config
-- if you dont use UWSM add your auto start programs here, otherwise use XDG autostart https://wiki.archlinux.org/title/XDG_Autostart

hl.on("hyprland.start", function ()
    -- Sunshine needs WAYLAND_DISPLAY etc. in systemd's environment, so start it after the export.
    hl.exec_cmd("dbus-update-activation-environment --systemd --all && systemctl --user start sunshine")
    hl.exec_cmd("noctalia")
    hl.exec_cmd("xhost +SI:localuser:root")
end)
