{pkgs, ...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    radeontop # iGPU load while transcoding
  ];

  programs.zsh.shellAliases = {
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
}
