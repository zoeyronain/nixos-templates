{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/backup.nix
    ../../modules/standby.nix
    ../../modules/vaultwarden.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "vaultwarden";

  environment.systemPackages = with pkgs; [
    sqlite
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  # (>= 24.11 also makes the data dir /var/lib/vaultwarden.)
  system.stateVersion = "26.11";
}
