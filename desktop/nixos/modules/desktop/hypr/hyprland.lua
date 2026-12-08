-- Hyprland (Lua) config, managed by Home Manager from the flake
-- (modules/desktop/hypr). config/monitors.lua only pins the VM's virtual
-- display; real outputs get Hyprland's preferred mode and auto placement.

require("config.animations")
require("config.autostart")
require("config.colors")
require("config.decorations")
require("config.variables")
require("config.environment")
require("config.inputs")
require("config.binds")
require("config.misc")
require("config.monitors")
require("config.windowrules")
require("config.workspaces")

hl.window_rule({
  match   = { class = "waterfox" },
  opacity = "1.0 override 1.0 override 1.0 override",
})

hl.window_rule({
  match   = { class = "code" },
  opacity = "1.0 override 1.0 override 1.0 override",
})

hl.window_rule({
  match   = { class = "vesktop" },
  opacity = "1.0 override 1.0 override 1.0 override",
})

hl.window_rule({
  match   = { class = "termius" },
  opacity = "1.0 override 1.0 override 1.0 override",
})

hl.window_rule({
   match   = { class = "kitty" },
   opacity = "1.0 override 1.0 override 1.0 override",
})

hl.window_rule({
    name = "fish-to-dish-overlay",
    match = { 
        class = "^steam_app_3399960$",
   
    },
    float = true,
    pin = true,
    no_focus = true,
    no_initial_focus = true,
    no_blur = true,
    no_shadow = true,
    
    -- Absolute Positioning Array: {X, Y}
    -- Options below vary based on which monitor you want the widget anchored to:
    size = {400, 400},
    -- CHOICE A: Bottom Right of your MAIN 2560x1440p monitor
    -- (2560 - 400 = 2160) and (1440 - 200 = 1240)
    move = {3440, 1925},


    suppress_event = "maximize fullscreen activate"
    
    -- CHOICE B: Bottom Right of your SECONDARY 4K monitor
    -- Assuming your 4K monitor sits to the RIGHT of your main monitor (X offsets from 2560):
    -- X = 2560 + (3840 - 400) = 6000
    -- Y = 2160 - 200 = 1960
    -- move = {6000, 1960}
})


hl.bind("CTRL + SHIFT + S", hl.dsp.exec_cmd("zipline-screenshot"), {
    description = "screenshot",
})



hl.on("hyprland.start", function () 
  hl.exec_cmd("vesktop")
  hl.exec_cmd("steam")
--  hl.exec_cmd("/home/zastra/.local/bin/sunshine-start.sh")
  hl.exec_cmd("firefox") -- waterfox isn't packaged in nixpkgs
  hl.exec_cmd("/home/zastra/.webcatalog/The Lounge/The Lounge")
end)

local terminal = "kitty"
local editor = "code"
local file_manager= "nemo"
local browser= "firefox"

hl.config({
	input = {
		kb_options = "ctrl:swap_lalt_lctl,ctrl:swap_ralt_rctl",
	},
    general = {
    gaps_in = 5,
    gaps_out = 10,
  },

  decoration = {
    rounding = 20,
    rounding_power = 2,

    shadow = {
      enabled = true,
      range = 4,
      render_power = 3,
      color = 0xee1a1a1a,
    },

    blur = {
      enabled = true,
      size = 3,
      passes = 2,
      vibrancy = 0.1696,
    },
  },
})



-- For Noctalia Color templates. Noctalia writes ~/.config/hypr/noctalia.lua
-- itself, so it doesn't exist until Noctalia first runs.
pcall(function() require("noctalia").apply_theme() end)

-- >>> HYPRLAND VISUAL EDITOR (HVE) <<<
pcall(function() dofile(os.getenv("HOME") .. "/.cache/noctalia/HVE/overlay.lua") end)
-- <<< HYPRLAND VISUAL EDITOR (HVE) <<<
