{
  flake.modules.homeManager.gaming = {pkgs, ...}: {
    home.packages = with pkgs; [
      prismlauncher
      lutris
      heroic
      protonup-rs
      moonlight-qt
    ];
  };
}
