# Umbriel, Noctalia's Wayland compositor, as a second login session next to Hyprland
# (pick "Umbriel" in the greeter). The NixOS module registers the session and the screen
# sharing portal; the config is a TOML file in the private site repo
# (site.paths.desktop_umbriel): dwindle layout (no scrolling), same monitors, workspaces,
# binds and rules as the Hyprland setup. Check it with `umbriel config validate`.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
  umbrielDir = "${inputs.site}/${site.paths.desktop_umbriel}";
in {
  flake.modules.nixos.desktop = {
    imports = [inputs.umbriel.nixosModules.default];
    programs.umbriel.enable = true;
  };

  flake.modules.homeManager.desktop = {
    xdg.configFile."umbriel/config.toml".source = "${umbrielDir}/config.toml";
  };
}
