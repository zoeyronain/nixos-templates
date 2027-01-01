{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/thelounge.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "thelounge";

  environment.systemPackages = with pkgs; [
    sqlite # inspect message logs: sqlite3 /var/lib/thelounge/logs/<user>.sqlite3
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
