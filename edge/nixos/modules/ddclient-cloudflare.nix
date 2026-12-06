# Cloudflare dynamic DNS with ddclient. Reusable: import it in any host and set
# `ddns.cloudflare.records`.
#
# Credentials live outside the Nix store in /var/lib/secrets/ddclient-cloudflare.conf
# (root:root 0600), in ddclient syntax, either
#   login=token
#   password=<API token with Zone:DNS:Edit + Zone:Read>
# or, with the Global API Key,
#   login=<cloudflare account email>
#   password=<global API key>
# ddclient stays inactive until that file exists.
{
  config,
  lib,
  ...
}: let
  cfg = config.ddns.cloudflare;
  secrets = "/var/lib/secrets/ddclient-cloudflare.conf";

  zoneBlocks = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (zone: hosts: ''
      zone=${zone}
      ${lib.concatStringsSep "," hosts}
    '') (lib.filterAttrs (_: hosts: hosts != []) cfg.records)
  );
in {
  options.ddns.cloudflare.records = lib.mkOption {
    type = lib.types.attrsOf (lib.types.listOf lib.types.str);
    default = {};
    example = {
      "example.com" = [
        "example.com"
        "*.example.com"
      ];
    };
    description = "A records to keep pointed at this host's public IPv4, grouped by Cloudflare zone.";
  };

  config = {
    services.ddclient = {
      enable = true;
      protocol = "cloudflare";
      secretsFile = secrets;
      usev4 = "webv4, webv4=ipify-ipv4";
      usev6 = ""; # no public IPv6 here
      interval = "5min";
      domains = [];
      extraConfig = zoneBlocks;
    };

    systemd.services.ddclient.unitConfig.ConditionPathExists = secrets;

    systemd.tmpfiles.rules = ["d /var/lib/secrets 0700 root root -"];
  };
}
