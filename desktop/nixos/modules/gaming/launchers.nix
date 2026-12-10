{
  flake.modules.homeManager.gaming = {pkgs, ...}: {
    home.packages = with pkgs; [
      prismlauncher
      lutris
      protonup-rs
      moonlight-qt
    ];
  };
}
