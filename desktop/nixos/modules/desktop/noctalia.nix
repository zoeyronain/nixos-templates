# Noctalia shell (bar, launcher, notifications, lock, OSD).
# Started by Hyprland (hyprland.lua), not by systemd.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
  noctaliaDir = "${inputs.site}/${site.paths.desktop_noctalia}";
in {
  flake.modules.nixos.desktop = {pkgs, ...}: {
    # Backends for Noctalia's Wi-Fi, Bluetooth, power-profile and battery widgets.
    networking.networkmanager.enable = true;
    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
    };
    services.power-profiles-daemon.enable = true;
    services.upower.enable = true;
    # Lets the headsetcontrol plugin reach the headset without root.
    services.udev.packages = [pkgs.headsetcontrol];

    nix.settings = {
      extra-substituters = ["https://noctalia.cachix.org"];
      extra-trusted-public-keys = [
        "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      ];
    };
  };

  flake.modules.homeManager.desktop = {pkgs, ...}: {
    imports = [inputs.noctalia.homeModules.default];

    home.packages = with pkgs; [
      # The "Hyprland Settings" plugin checks its config with `luac -p`; it needs the
      # Lua version Hyprland is built against.
      lua5_5
      # Programs the enabled Noctalia plugins call (the list is in config.toml). headroom's
      # codex is in dev/ai-agents.nix.
      alacritty # agy
      fzf # file-search
      jq # file-search
      ncdu # file-search
      gtk3 # spotify (gtk-launch)
      libnotify # spotify (notify-send)
      spotify-player # spotify
      python3Packages.syncedlyrics # spotify-lyrics
      headsetcontrol
      herdr
      linux-wallpaperengine # w-engine
      opencode # opencode-companion
      # pixel-buds. Its Bluetooth library (bluer 0.17.3) does not compile with the newer Rust
      # in nixpkgs: calls that ignore their result must now say its type, `()`. Drop this
      # once plain `pbpctrl` builds again.
      (pbpctrl.overrideAttrs (old: {
        nativeBuildInputs = old.nativeBuildInputs ++ [perl];
        postPatch =
          (old.postPatch or "")
          + ''
            find "$cargoDepsCopy" -path '*/bluer-0.17.3/src/*.rs' -exec perl -0pi -e \
              's/(?<!=\n)^(\s+)((?:self|proxy)\s*\.(?:call_method|method_call)\([^;]*?\.await\?;)/$1let () = $2/mg' {} +
          '';
      }))
      sshfs # phone-connect
      glib # phone-connect (gdbus)
      tmuxp # tmux-provider
    ];

    # Local plugins, not in any Noctalia plugin source.
    xdg.dataFile."noctalia/plugins/ram-temps".source = "${noctaliaDir}/plugins/ram-temps";
    xdg.dataFile."noctalia/plugins/openlinkhub-fans".source = "${noctaliaDir}/plugins/openlinkhub-fans";

    # Per-session drop-ins: hyprland.lua (site) links one of these to
    # ~/.config/noctalia/session.toml before starting Noctalia. The iGPU (VM) session
    # gets the one without the widgets that read the NVIDIA card.
    xdg.dataFile."noctalia-sessions/session-default.toml".text = builtins.readFile "${noctaliaDir}/session-default.toml";
    xdg.dataFile."noctalia-sessions/session-igpu.toml".text = builtins.readFile "${noctaliaDir}/session-igpu.toml";

    programs.noctalia = {
      enable = true;
      # Defaults from the private site repo (site.paths.desktop_noctalia); changes
      # made in the settings UI still apply at runtime on top of them.
      # Strings are taken as file contents (a string path would be written as text).
      settings = builtins.readFile "${noctaliaDir}/config.toml";
      customPalettes."spring-toothless-and-stitch-by-tsaoshin-dejgysr-rb" = builtins.readFile "${noctaliaDir}/palettes/spring-toothless-and-stitch-by-tsaoshin-dejgysr-rb.json";
    };
  };
}
