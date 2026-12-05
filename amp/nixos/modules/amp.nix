# CubeCoders AMP via nix-amp (github:whitestrake/nix-amp), replacing the Debian 13
# VM 145 (amp.<mc-domain>, <amp-old-ip>). Instances run natively (no Podman),
# like on the old VM:
#
#   ADS01       :8080 (0.0.0.0)            management UI
#   Velocity01  web 127.0.0.1:8081, game 29565   VelocityProxy, Corretto 25, 1 GB
#   Vanilla01   web 127.0.0.1:8082, game 25565   Paper,         Corretto 25, 8 GB
#   Hardcore01  web 127.0.0.1:8083, game 24575   Purpur,        Corretto 25, 6 GB
#   FTB01       web 127.0.0.1:8084, game 25568   Forge,         Corretto 21, 8 GB
#
# The instances' AMP configs name their Java by absolute Debian path
# (Java.JavaVersion=/usr/lib/jvm/java-2X-amazon-corretto/bin/java), so the same
# paths are provided here as links to nixpkgs' Corretto JDKs. Restored backups
# then run unchanged.
#
# ADS01 is created by nix-amp's bootstrap with admin user "admin"; its password is
# generated once into /var/lib/secrets/amp-admin-password (root 0600). No licence
# is configured here: it is entered in the ADS web UI (a second licence; the old VM
# keeps its own).
{ lib, pkgs, ... }:
let
  adminPasswordFile = "/var/lib/secrets/amp-admin-password";
in
{
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "ampinstmgr" ];

  services.amp = {
    enable = true;
    ads.bootstrap = {
      adminUsername = "admin";
      inherit adminPasswordFile;
    };
    ads.settings = {
      createInContainers = false; # native instances, like VM 145
      allowAnalytics = false;
    };
  };

  # Java at the paths the old instances' configs use.
  systemd.tmpfiles.settings."20-amp-java" = {
    "/usr/lib/jvm/java-21-amazon-corretto".L.argument = "${pkgs.corretto21}";
    "/usr/lib/jvm/java-25-amazon-corretto".L.argument = "${pkgs.corretto25}";
  };

  # Generate the ADS admin password once, before nix-amp's bootstrap reads it.
  systemd.services.amp-admin-password = {
    description = "Generate the AMP ADS admin password (once)";
    wantedBy = [ "multi-user.target" ];
    before = [ "ampads-bootstrap.service" ];
    requiredBy = [ "ampads-bootstrap.service" ];
    unitConfig.ConditionPathExists = "!${adminPasswordFile}";
    serviceConfig.Type = "oneshot";
    script = ''
      install -d -m 0700 /var/lib/secrets
      umask 077
      ${pkgs.openssl}/bin/openssl rand -base64 24 | tr -d '\n=+/' > ${adminPasswordFile}
    '';
  };

  # ADS web UI; AMP's own firewall sync (enabled by default) opens the instances'
  # declared game ports.
  networking.firewall.allowedTCPPorts = [ 8080 ];
}
