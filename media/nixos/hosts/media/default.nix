{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/media.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/seerr.nix
    ../../modules/arr.nix
    ../../modules/ffmpeg.nix
  ];

  networking.hostName = "media";

  environment.systemPackages = with pkgs; [
    libva-utils # vainfo: check VA-API on the iGPU
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
