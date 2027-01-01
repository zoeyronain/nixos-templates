# Host firewall: firewalld (nftables backend), imported by every server template.
#
# Ports open to everyone go in networking.firewall.allowedTCPPorts / allowedUDPPorts
# as usual (the firewalld backend turns them into the zone `nixos-fw-default`). Ports
# for particular sources only go in `firewall.allowFrom`, which becomes firewalld rich
# rules in the same zone. SSH (and mosh) are those: reachable from the LAN only.
#
# The firewalld backend ignores networking.firewall.extraCommands and
# extraInputRules, so nothing may set extraInputRules (asserted below), and modules'
# `openFirewall` options that rely on them (e.g. Prometheus exporters) must stay off.
{
  config,
  lib,
  site,
  ...
}: let
  cfg = config.firewall;
  rule = source: protocol: port: {
    "@family" =
      if lib.hasInfix ":" source
      then "ipv6"
      else "ipv4";
    source."@address" = source;
    port = {
      "@port" = toString port;
      "@protocol" = protocol;
    };
    accept = "";
  };
in {
  options.firewall.allowFrom = lib.mkOption {
    type = lib.types.listOf (
      lib.types.submodule {
        options = {
          source = lib.mkOption {
            type = lib.types.str;
            description = "Source address or CIDR.";
          };
          # A port number, or a range as a string such as "60000-61000".
          tcp = lib.mkOption {
            type = lib.types.listOf (lib.types.either lib.types.port lib.types.str);
            default = [];
          };
          udp = lib.mkOption {
            type = lib.types.listOf (lib.types.either lib.types.port lib.types.str);
            default = [];
          };
        };
      }
    );
    default = [];
    description = "Ports reachable only from the given sources.";
  };

  config = {
    networking.firewall.enable = true;
    networking.nftables.enable = true;
    services.firewalld.enable = true;

    # SSH from the LAN only (the deploy scripts, the admin machine and pve are on it;
    # comin needs no inbound access).
    services.openssh.openFirewall = false;
    #
    # Mosh rides on SSH (it logs in over SSH, then switches to UDP 60000-61000), so it is
    # on wherever SSH is, and open to the same LAN only.
    programs.mosh = lib.mkIf config.services.openssh.enable {
      enable = true;
      openFirewall = false;
    };
    firewall.allowFrom = lib.mkIf config.services.openssh.enable [
      {
        source = site.lan.cidr;
        tcp = config.services.openssh.ports;
        udp = ["60000-61000"];
      }
    ];

    services.firewalld.zones.nixos-fw-default.rules =
      lib.concatMap (
        a: map (rule a.source "tcp") a.tcp ++ map (rule a.source "udp") a.udp
      )
      cfg.allowFrom;

    assertions = [
      {
        assertion = config.networking.firewall.extraInputRules == "";
        message = ''
          firewalld ignores networking.firewall.extraInputRules (here:
          ${config.networking.firewall.extraInputRules}); use firewall.allowFrom,
          and turn off `openFirewall` on modules that add such rules.
        '';
      }
    ];
  };
}
