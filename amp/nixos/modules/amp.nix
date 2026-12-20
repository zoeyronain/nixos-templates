# CubeCoders AMP via nix-amp (github:whitestrake/nix-amp), replacing the Debian 13
# VM 145 (amp.<mc-domain>, <amp-old-ip>). Instances run natively (no Podman),
# like on the old VM:
#
#   ADS01       :8080 (0.0.0.0)            management UI
#   Vanilla01   web 127.0.0.1:8082, game 25565   Paper,         Corretto 25, 8 GB
#   FTB01       web 127.0.0.1:8084, game 25568   Forge,         Corretto 21, 8 GB
#   Velocity01 and Hardcore01 are retired (cutover 2026-12-05): their instances stay
#   stopped. Vanilla01 used to sit behind Velocity on 25566 and now takes 25565 itself.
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
{
  lib,
  pkgs,
  nix-amp,
  site,
  ...
}: let
  adminPasswordFile = "/var/lib/secrets/amp-admin-password";

  # The JDK with OpenSSL on LD_LIBRARY_PATH. Plugins that unpack a native library and
  # load it at runtime look for distro libraries the usual way, which NixOS doesn't
  # have: Geyser's NetherNet (Bedrock) transport failed with "libcrypto.so.3: cannot
  # open shared object file". nix-amp's NIX_LD_LIBRARY_PATH doesn't help here, since
  # java is a Nix binary, not one run through nix-ld.
  withNativeLibs = jdk:
    pkgs.symlinkJoin {
      name = "${jdk.name}-native-libs";
      paths = [jdk];
      nativeBuildInputs = [pkgs.makeWrapper];
      postBuild = ''
        wrapProgram $out/bin/java --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [pkgs.openssl]}
      '';
    };
in {
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) ["ampinstmgr"];

  services.amp = {
    enable = true;
    # nix-amp still pins 2.8.0.10; this is upstream's 2.8.0.12 (hash = the SHA256 in
    # CubeCoders' apt Packages index). Drop the override once nix-amp ships 2.8.0.12
    # or newer (a flake-update PR bumps the lock), or it keeps pinning this version.
    package = nix-amp.packages.${pkgs.stdenv.hostPlatform.system}.ampinstmgr.overrideAttrs (old: rec {
      version = "2.8.0.12";
      src = pkgs.fetchurl {
        url = "https://repo.cubecoders.com/ampinstmgr-${version}.x86_64.deb";
        hash = "sha256-OPTOYRJtY+9uekmdCFqZoCoUSq4smqjv9buV/Z+KZPc=";
      };
    });
    ads.bootstrap = {
      adminUsername = "admin";
      inherit adminPasswordFile;
    };
    ads.settings = {
      createInContainers = false; # native instances, like VM 145
      allowAnalytics = false;
      # The restored instances log in through ADS (their LoginSettings point at
      # http://localhost:8080/, as on VM 145); without this ADS refuses them:
      # "Authentication passthru is disabled on the controller".
      enablePassthruAuth = true;
      # ADS starts the instances flagged start-on-boot once it is up itself.
      autoStartInstances = true;
    };
    # nix-amp's sync only works with the iptables backend; firewalld is used here
    # (modules/firewall.nix), so the instances' ports are declared below instead.
    firewallSync.enable = false;
  };

  # The ampinstmgr package also ships upstream's ampfirewall.{service,timer}, which run
  # /opt/cubecoders/amp/ampinstmgr (absent here) and only make sense with firewallSync:
  # mask them, or the timer keeps failing every five minutes.
  systemd.services.ampfirewall.enable = false;
  systemd.timers.ampfirewall.enable = false;

  # Java at the paths the old instances' configs use. "L+" replaces an existing
  # link; plain "L" leaves it alone, so a changed JDK would never reach the path.
  systemd.tmpfiles.settings."20-amp-java" = {
    "/usr/lib/jvm/java-21-amazon-corretto"."L+".argument = "${withNativeLibs pkgs.corretto21}";
    "/usr/lib/jvm/java-25-amazon-corretto"."L+".argument = "${withNativeLibs pkgs.corretto25}";
  };

  # Generate the ADS admin password once, before nix-amp's bootstrap reads it.
  systemd.services.amp-admin-password = {
    description = "Generate the AMP ADS admin password (once)";
    wantedBy = ["multi-user.target"];
    before = ["ampads-bootstrap.service"];
    requiredBy = ["ampads-bootstrap.service"];
    unitConfig.ConditionPathExists = "!${adminPasswordFile}";
    serviceConfig.Type = "oneshot";
    script = ''
      install -d -m 0700 /var/lib/secrets
      umask 077
      ${pkgs.openssl}/bin/openssl rand -base64 24 | tr -d '\n=+/' > ${adminPasswordFile}
    '';
  };

  # Ports of the instances (read from their configs on 2026-12-04). A new instance or
  # a changed port must be added here: AMP no longer opens ports itself.
  #   ADS01       web 8080 (the edge proxies amp.<mc-domain>)
  #   Vanilla01   game 25565 (direct since Velocity was retired), Geyser 19132/udp,
  #               voice chat 22456/udp, BlueMap 9503 and ImageFrame 8517 (the edge
  #               proxies both), UnifiedMetrics 9100
  #   (Velocity01's Plan 8804 and Hardcore01's 9502/9101 stay listed below until
  #   those instances are deleted.)
  #   Hardcore01  BlueMap 9502, UnifiedMetrics 9101
  #   FTB01       game 25568 (not behind the proxy)
  #   all four    AMP SFTP 2224-2227
  # The instances' own web ports (8081-8084) are reached by ADS over localhost.
  networking.firewall = {
    allowedTCPPorts = [
      8080
      25565
      25568
    ];
    allowedUDPPorts = [
      19132
      22456
    ];
  };
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [
        8804
        9502
        9503
        8517
        2224
        2225
        2226
        2227
      ];
    }
    {
      source = site.ip.monitoring;
      tcp = [
        9100
        9101
      ];
    }
  ];
}
