# Stylix: one base16 scheme (duskfox, from tinted-theming/schemes) for GTK, Qt,
# kitty and fonts. The Hyprland and Noctalia configs come from the private
# `site` repo as plain files and keep their own colours.
{inputs, ...}: {
  flake.modules.nixos.desktop = {pkgs, ...}: {
    imports = [inputs.stylix.nixosModules.stylix];

    stylix = {
      enable = true;
      # Stylix master (the newest) still reports release 26.11 while nixos-unstable is
      # 27.05, so the release check warns on every build (twice: the gpu-unlock
      # specialisation evaluates the config again). Home Manager gets this through
      # homeManagerIntegration.followSystem. Re-enable once Stylix catches up.
      enableReleaseChecks = false;
      polarity = "dark";
      base16Scheme = {
        system = "base16";
        name = "duskfox";
        author = "EdenEast (https://github.com/EdenEast)";
        variant = "dark";
        palette = {
          base00 = "232136";
          base01 = "2d2a45";
          base02 = "373354";
          base03 = "47407d";
          base04 = "6e6a86";
          base05 = "e0def4";
          base06 = "cdcbe0";
          base07 = "e2e0f7";
          base08 = "eb6f92";
          base09 = "ea9a97";
          base0A = "f6c177";
          base0B = "a3be8c";
          base0C = "9ccfd8";
          base0D = "569fba";
          base0E = "c4a7e7";
          base0F = "eb98c3";
        };
      };
      fonts = {
        sizes.terminal = 11;
        monospace = {
          package = pkgs.nerd-fonts.jetbrains-mono;
          name = "JetBrainsMono Nerd Font";
        };
        sansSerif = {
          package = pkgs.noto-fonts;
          name = "Noto Sans";
        };
        serif = {
          package = pkgs.noto-fonts;
          name = "Noto Serif";
        };
      };
    };

    # Noctalia's own config and palette are set in noctalia.nix; don't let stylix write it too.
    # River is not used; its Stylix target still sets the option Home Manager renamed to
    # river-classic, which prints an evaluation warning on every build.
    home-manager.sharedModules = [
      {
        stylix.targets.noctalia.enable = false;
        stylix.targets.river.enable = false;
      }
    ];
  };
}
