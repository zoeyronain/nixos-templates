-- Monitor wiki https://wiki.hypr.land/Configuring/Basics/Monitors/
-- Only the Proxmox VM's virtual display is pinned. Any other output gets
-- Hyprland's defaults (preferred mode, automatic position).

hl.monitor({
    output   = "Virtual-1",
    mode     = "1920x1080@60",
    position = "auto",
    scale    = 1,
})
