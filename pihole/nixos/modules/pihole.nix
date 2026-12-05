# Pi-hole (FTL 6.9 + web 6.6.1): the LAN's BACKUP DNS resolver with ad blocking.
# Technitium (CT 808, <technitium-ip>) is the primary; this replaces the Pi-hole on
# CT 116 at the same address, <pihole-ip>.
#
# Declarative here (pihole.toml is generated into the Nix store, read-only):
#   upstreams, listening, rate limit, web server, the four block lists.
# Kept in /var/lib/pihole/gravity.db (copied from CT 116 by
# scripts/migrate-pihole.sh, edited in the web UI):
#   the allowlist and deny regexes, groups ("Homelab" = no blocking) and their
#   clients (by MAC address).
#
# Secret, root 0600, never in the Nix store:
#   /var/lib/secrets/pihole.env   web UI password, as FTLCONF_webserver_api_password
#                                 (Pi-hole) and PIHOLE_PASSWORD (exporter).
# Generated on first boot by pihole-password-init; read it with the `phpw` alias.
{ pkgs, site, ... }:
let
  secretFile = "/var/lib/secrets/pihole.env";
in
{
  services.pihole-ftl = {
    enable = true;
    openFirewallDNS = true;
    openFirewallWebserver = true;
    queryLogDeleter.enable = true; # keep 90 days of query history (module default)

    # Same adlists as CT 116 (and as Technitium's, see ../../technitium). Added
    # through the API at start if missing, then `pihole -g` rebuilds gravity.
    lists = [
      {
        url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts";
        description = "StevenBlack unified hosts";
      }
      {
        url = "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/adblock/pro.txt";
        description = "hagezi pro";
      }
      {
        url = "https://raw.githubusercontent.com/r0xd4n3t/pihole-adblock-lists/refs/heads/main/pihole_adlists.txt";
        description = "r0xd4n3t";
      }
      {
        url = "https://big.oisd.nl";
        description = "oisd big";
      }
    ];

    # Only the settings CT 116 changed from Pi-hole's defaults.
    settings = {
      dns = {
        upstreams = [
          "1.1.1.1"
          "1.0.0.1"
          "208.67.220.220"
          "208.67.222.222"
        ];
        interface = "eth0";
        listeningMode = "BIND";
        rateLimit.count = 1500;
      };
      dhcp.active = false;
      # No NTP server or clock sync: an unprivileged LXC can't set the clock.
      ntp = {
        ipv4.active = false;
        ipv6.active = false;
        sync.active = false;
      };
      webserver = {
        session.timeout = 604800; # stay logged in for a week
        headers = [
          "X-DNS-Prefetch-Control: off"
          "Content-Security-Policy: default-src 'self' 'unsafe-inline';"
          "X-Frame-Options: DENY"
          "X-XSS-Protection: 0"
          "X-Content-Type-Options: nosniff"
          "Referrer-Policy: strict-origin-when-cross-origin"
        ];
      };
      misc.dnsmasq_lines = [ "edns-packet-max=1232" ];
    };
  };

  # Web UI on http://<pihole-ip> (and https with a self-signed cert), like CT 116.
  services.pihole-web = {
    enable = true;
    ports = [
      "80o"
      "443os"
    ];
  };

  # --- Password ---------------------------------------------------------------
  systemd.services.pihole-password-init = {
    description = "Generate the Pi-hole web/API password if missing";
    wantedBy = [ "multi-user.target" ];
    before = [
      "pihole-ftl.service"
      "prometheus-pihole-exporter.service"
    ];
    unitConfig.ConditionPathExists = "!${secretFile}";
    serviceConfig.Type = "oneshot";
    path = [ pkgs.openssl ];
    script = ''
      umask 077
      install -d -m 0700 /var/lib/secrets
      pw=$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-24)
      printf 'FTLCONF_webserver_api_password=%s\nPIHOLE_PASSWORD=%s\n' "$pw" "$pw" > ${secretFile}.tmp
      mv ${secretFile}.tmp ${secretFile}
    '';
  };

  systemd.services.pihole-ftl = {
    requires = [ "pihole-password-init.service" ];
    after = [ "pihole-password-init.service" ];
    # Never start without a password (FTL would come up with an open API).
    unitConfig.ConditionPathExists = secretFile;
    serviceConfig.EnvironmentFile = secretFile;
  };

  # --- Prometheus exporter (monitoring CT 803 scrapes <pihole-ip>:9617) ------
  services.prometheus.exporters.pihole = {
    enable = true;
    # Not openFirewall: it adds rules firewalld ignores. Only monitoring scrapes it.
    openFirewall = false;
    piholeHostname = "127.0.0.1";
    piholePort = 80;
    # password stays "" here (it would land in the Nix store and on the command
    # line); the exporter reads PIHOLE_PASSWORD from the environment file.
  };
  systemd.services.prometheus-pihole-exporter = {
    after = [
      "pihole-password-init.service"
      "pihole-ftl.service"
    ];
    unitConfig.ConditionPathExists = secretFile;
    serviceConfig.EnvironmentFile = secretFile;
  };

  # pihole-FTL binds 53 on eth0 only (BIND mode), so resolved's 127.0.0.53 stub
  # doesn't clash; the CT itself resolves through Proxmox's nameserver setting.

  firewall.allowFrom = [
    {
      source = site.ip.monitoring;
      tcp = [ 9617 ];
    }
  ];
}
