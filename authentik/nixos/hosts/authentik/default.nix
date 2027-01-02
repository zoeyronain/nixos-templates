{pkgs, ...}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/authentik.nix
    ../../modules/backup.nix
    ../../modules/standby.nix
  ];

  networking.hostName = "authentik";

  environment.systemPackages = with pkgs; [
    openldap # ldapsearch, for testing the LDAP outpost
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
