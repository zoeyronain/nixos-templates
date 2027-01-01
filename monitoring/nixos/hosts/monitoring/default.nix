{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/prometheus.nix
    ../../modules/grafana.nix
    ../../modules/orb.nix
    ../../modules/logs.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/dashboards.nix
  ];

  networking.hostName = "monitoring";

  environment.systemPackages = with pkgs; [
    sqlite
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
