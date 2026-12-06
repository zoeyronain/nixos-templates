{
  pkgs,
  username,
  ...
}: {
  home.username = username;
  home.homeDirectory = "/home/${username}";
  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    htop
    ripgrep
    fd
    ncdu
    radeontop # iGPU load while transcoding
  ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    history = {
      size = 50000;
      ignoreDups = true;
      share = true;
    };
    shellAliases = {
      # Plex
      plexl = "journalctl -u plex -f";
      plexr = "sudo systemctl restart plex";
      # Jellyfin
      jfl = "journalctl -u jellyfin -f";
      jfr = "sudo systemctl restart jellyfin";
      # iGPU
      gpu = "vainfo --display drm --device /dev/dri/renderD128 2>&1 | grep -E 'Driver version|VAProfile(H264|HEVC|AV1)' | head";
      gputop = "sudo radeontop";
      # Seerr
      seerrl = "journalctl -u seerr -f";
      seerrr = "sudo systemctl restart seerr";
      rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#media";
    };
  };

  programs.git.enable = true;
  programs.starship.enable = true;
  programs.home-manager.enable = true;
}
